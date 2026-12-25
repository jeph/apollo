from __future__ import annotations

import base64
import datetime as dt
from urllib import parse as urllib_parse

import pytest

from apollo_plugin.credentials import crypto_adapter
from apollo_plugin.credentials import domain as credentials_domain
from apollo_plugin.pairing import domain as pairing_domain
from apollo_plugin.relay import domain as relay_domain
from apollo_plugin.rpc import domain as rpc_domain

UTC = dt.UTC


class _MemorySecretsRepository:
    def __init__(self, bundle: credentials_domain.SecretsBundle | None = None) -> None:
        self._bundle = bundle

    def load(self) -> credentials_domain.SecretsBundle | None:
        return self._bundle

    def save(self, bundle: credentials_domain.SecretsBundle) -> None:
        self._bundle = bundle


class _MemoryPairingTokenStore:
    def __init__(self) -> None:
        self.token: pairing_domain.PairingToken | None = None

    def save(self, token: pairing_domain.PairingToken) -> None:
        self.token = token

    def load(self) -> pairing_domain.PairingToken | None:
        return self.token

    def consume(
        self,
        challenge_id: str,
        now: dt.datetime,
    ) -> pairing_domain.PairingToken | None:
        if self.token is None:
            return None
        if self.token.is_expired(now):
            self.token = None
            return None
        if self.token.challenge_id != challenge_id:
            return None
        consumed = self.token
        self.token = None
        return consumed


class _DeterministicRandomBytes:
    def __init__(self, chunks: list[bytes]) -> None:
        self._chunks = list(chunks)

    def token_bytes(self, nbytes: int) -> bytes:
        chunk = self._chunks.pop(0)
        assert len(chunk) == nbytes
        return chunk


class _MutableClock:
    def __init__(self, initial: dt.datetime) -> None:
        self.now = initial

    def __call__(self) -> dt.datetime:
        return self.now


def _make_pairing_service(
    *,
    now: dt.datetime | None = None,
    relay_url: str | None = "wss://relay.example.com",
    relay_password: str | None = None,
    random_chunks: list[bytes] | None = None,
    existing_bundle: credentials_domain.SecretsBundle | None = None,
) -> tuple[
    pairing_domain.PairingService,
    credentials_domain.SecretsService,
    _MemoryPairingTokenStore,
    _MutableClock,
]:
    clock = _MutableClock(now or dt.datetime(2026, 12, 11, 15, 0, tzinfo=UTC))
    key_generator = crypto_adapter.X25519KeyPairGenerator()
    secrets_service = credentials_domain.SecretsService(
        repository=_MemorySecretsRepository(existing_bundle),
        key_generator=key_generator,
        clock=clock,
    )
    token_store = _MemoryPairingTokenStore()
    chunks = (
        random_chunks
        if random_chunks is not None
        else [
            bytes([0x10] * pairing_domain.CHALLENGE_ID_BYTE_LENGTH),
            bytes([0x20] * credentials_domain.KEY_BYTE_LENGTH),
            bytes([0x30] * credentials_domain.KEY_BYTE_LENGTH),
            bytes([0x40] * credentials_domain.KEY_BYTE_LENGTH),
            bytes([0x50] * pairing_domain.DEVICE_ID_BYTE_LENGTH),
        ]
    )
    service = pairing_domain.PairingService(
        secrets_service=secrets_service,
        token_store=token_store,
        clock=clock,
        random_bytes=_DeterministicRandomBytes(chunks),
        relay_resolver=lambda: (
            None
            if relay_url is None
            else relay_domain.RelayConfig(relay_url, relay_password=relay_password)
        ),
    )
    return service, secrets_service, token_store, clock


class TestPairingPayloadCodec:
    def test_should_round_trip_pairing_payload_uri_including_path_and_port(
        self,
    ) -> None:
        keypair = crypto_adapter.X25519KeyPairGenerator().generate()
        payload = pairing_domain.PairingPayload(
            version=pairing_domain.PAIRING_CODE_VERSION,
            relay_url="wss://relay.example.com:8443/apollo/",
            mailbox_id=keypair.mailbox_id,
            public_key=keypair.public_key,
            pairing_secret=bytes(range(32)),
            challenge_id="AAECAwQFBgcICQoLDA0ODw",
        )

        encoded = payload.encode_code()
        decoded = pairing_domain.PairingPayload.decode_code(f"  {encoded}\n")

        assert encoded.startswith("apollo://pair?v=1&")
        assert encoded.endswith("&challenge=AAECAwQFBgcICQoLDA0ODw")
        assert decoded == pairing_domain.PairingPayload(
            version=pairing_domain.PAIRING_CODE_VERSION,
            relay_url="wss://relay.example.com:8443/apollo",
            mailbox_id=keypair.mailbox_id,
            public_key=keypair.public_key,
            pairing_secret=bytes(range(32)),
            challenge_id="AAECAwQFBgcICQoLDA0ODw",
        )

    @pytest.mark.parametrize("password", ["pässword &=+/#%🔑"])
    def test_should_carry_the_relay_password_without_exposing_it_in_repr(
        self, password: str
    ) -> None:
        service, _, _, _ = _make_pairing_service(relay_password=password)

        issued = service.create_pairing_session()
        decoded = pairing_domain.PairingPayload.decode_code(issued.pairing_code)

        assert decoded.relay_password == password
        assert decoded == issued.payload
        assert password not in repr(issued)

    @pytest.mark.parametrize(
        "suffix", ["&relay_password=", "&relay_password=a&relay_password=b"]
    )
    def test_should_reject_an_empty_or_repeated_relay_password(
        self, suffix: str
    ) -> None:
        service, _, _, _ = _make_pairing_service()
        code = service.create_pairing_session().pairing_code

        with pytest.raises(
            pairing_domain.InvalidPairingCodeError, match="relay_password"
        ):
            pairing_domain.PairingPayload.decode_code(f"{code}{suffix}")

    @pytest.mark.parametrize(
        "raw_code",
        [
            "",
            "   ",
            "https://pair?v=2",
            "apollo://wrong?v=1",
            "apollo://pair/extra?v=1",
            "apollo://pair?v=1&relay=wss://relay.example.com",
            "apollo://pair?v=notanint&relay=wss://r&mailbox=m&pk=a&psk=b&challenge=c",
        ],
    )
    def test_should_reject_malformed_pairing_codes(self, raw_code: str) -> None:
        with pytest.raises(pairing_domain.InvalidPairingCodeError):
            pairing_domain.PairingPayload.decode_code(raw_code)

    def test_should_reject_pairing_code_with_mismatched_mailbox_id(self) -> None:
        keypair_a = crypto_adapter.X25519KeyPairGenerator().generate()
        keypair_b = crypto_adapter.X25519KeyPairGenerator().generate()
        valid = pairing_domain.PairingPayload(
            version=pairing_domain.PAIRING_CODE_VERSION,
            relay_url="wss://relay.example.com",
            mailbox_id=keypair_a.mailbox_id,
            public_key=keypair_a.public_key,
            pairing_secret=bytes([0xAB] * 32),
            challenge_id="AAECAwQFBgcICQoLDA0ODw",
        ).encode_code()
        tampered = valid.replace(keypair_a.mailbox_id, keypair_b.mailbox_id)

        with pytest.raises(
            pairing_domain.InvalidPairingCodeError,
            match="mailbox_id",
        ):
            pairing_domain.PairingPayload.decode_code(tampered)

    @pytest.mark.parametrize("version", ["2", "99"])
    def test_should_reject_pairing_code_with_unsupported_version(
        self, version: str
    ) -> None:
        keypair = crypto_adapter.X25519KeyPairGenerator().generate()
        valid = pairing_domain.PairingPayload(
            version=pairing_domain.PAIRING_CODE_VERSION,
            relay_url="wss://relay.example.com",
            mailbox_id=keypair.mailbox_id,
            public_key=keypair.public_key,
            pairing_secret=bytes([0xCD] * 32),
            challenge_id="AAECAwQFBgcICQoLDA0ODw",
        ).encode_code()
        other_version = valid.replace("v=1", f"v={version}")

        with pytest.raises(
            pairing_domain.InvalidPairingCodeError,
            match="version",
        ):
            pairing_domain.PairingPayload.decode_code(other_version)

    @pytest.mark.parametrize(
        "challenge_id",
        [
            "AAECAwQFBgcICQoLDA0ODw==",
            "AAECAwQFBgcICQoLDA0O",
            "not a challenge!",
            "défi-AQIDBAUGBwgJCgsMDQ",
        ],
    )
    def test_should_reject_pairing_code_with_malformed_challenge_id(
        self, challenge_id: str
    ) -> None:
        keypair = crypto_adapter.X25519KeyPairGenerator().generate()
        valid = pairing_domain.PairingPayload(
            version=pairing_domain.PAIRING_CODE_VERSION,
            relay_url="wss://relay.example.com",
            mailbox_id=keypair.mailbox_id,
            public_key=keypair.public_key,
            pairing_secret=bytes([0xEF] * 32),
            challenge_id="AAECAwQFBgcICQoLDA0ODw",
        ).encode_code()
        tampered = valid.replace(
            "AAECAwQFBgcICQoLDA0ODw", urllib_parse.quote(challenge_id)
        )

        with pytest.raises(
            pairing_domain.InvalidPairingCodeError,
            match="challenge_id",
        ):
            pairing_domain.PairingPayload.decode_code(tampered)


class TestPairingService:
    def test_should_create_expiring_session_and_initialize_identity_when_absent(
        self,
    ) -> None:
        start = dt.datetime(2026, 12, 11, 15, 0, tzinfo=UTC)
        service, secrets_service, token_store, _ = _make_pairing_service(now=start)

        issued = service.create_pairing_session(ttl_seconds=180)
        keypair = secrets_service.ensure_identity()

        assert issued.token.created_at == start
        assert issued.token.expires_at == start + dt.timedelta(seconds=180)
        assert issued.payload.mailbox_id == keypair.mailbox_id
        assert issued.payload.public_key == keypair.public_key
        assert issued.payload.challenge_id == issued.token.challenge_id
        assert issued.public_key_fingerprint == keypair.fingerprint
        assert token_store.token == issued.token
        assert (
            pairing_domain.PairingPayload.decode_code(issued.pairing_code)
            == issued.payload
        )

    def test_should_fail_creating_session_when_relay_url_is_unconfigured(self) -> None:
        service, _, _, _ = _make_pairing_service(relay_url=None)

        with pytest.raises(pairing_domain.RelayNotConfiguredError):
            service.create_pairing_session()

    @pytest.mark.parametrize("bad_ttl", [0, -10, 29, 901])
    def test_should_reject_ttl_outside_allowed_bounds(self, bad_ttl: int) -> None:
        service, _, _, _ = _make_pairing_service()

        with pytest.raises(ValueError, match="ttl_seconds"):
            service.create_pairing_session(ttl_seconds=bad_ttl)

    def test_should_expire_active_challenge_at_exact_expiry_timestamp(self) -> None:
        start = dt.datetime(2026, 12, 11, 15, 0, tzinfo=UTC)
        service, _, _, clock = _make_pairing_service(now=start)
        issued = service.create_pairing_session(ttl_seconds=60)

        clock.now = start + dt.timedelta(seconds=59)
        active = service.active_challenge()
        assert active is not None
        assert active.psk == issued.token.pairing_secret
        assert active.challenge_id == issued.token.challenge_id

        clock.now = start + dt.timedelta(seconds=60)
        assert service.active_challenge() is None

    def test_should_burn_token_issue_credentials_and_persist_paired_device(
        self,
    ) -> None:
        start = dt.datetime(2026, 12, 11, 15, 0, tzinfo=UTC)
        pair_time = start + dt.timedelta(seconds=20)
        challenge_id_bytes = bytes([0x11] * pairing_domain.CHALLENGE_ID_BYTE_LENGTH)
        pairing_secret = bytes([0x22] * credentials_domain.KEY_BYTE_LENGTH)
        device_secret = bytes([0x33] * credentials_domain.KEY_BYTE_LENGTH)
        preview_key = bytes([0x44] * credentials_domain.KEY_BYTE_LENGTH)
        device_id_bytes = bytes([0x55] * pairing_domain.DEVICE_ID_BYTE_LENGTH)
        service, secrets_service, token_store, clock = _make_pairing_service(
            now=start,
            random_chunks=[
                challenge_id_bytes,
                pairing_secret,
                device_secret,
                preview_key,
                device_id_bytes,
            ],
        )
        issued = service.create_pairing_session()
        clock.now = pair_time

        response = service.complete_pairing(
            issued.token.challenge_id,
            rpc_domain.PairRequest(device_name="Jeph's iPhone"),
        )

        expected_device_id = (
            base64.urlsafe_b64encode(device_id_bytes).rstrip(b"=").decode("ascii")
        )
        assert response == rpc_domain.PairResponse(
            device_id=expected_device_id,
            device_secret=base64.urlsafe_b64encode(device_secret).decode("ascii"),
            preview_key=base64.urlsafe_b64encode(preview_key).decode("ascii"),
        )
        assert token_store.token is None
        assert secrets_service.get_device(expected_device_id) == (
            credentials_domain.PairedDevice(
                device_id=expected_device_id,
                name="Jeph's iPhone",
                shared_secret=device_secret,
                preview_key=preview_key,
                paired_at=pair_time,
                last_seen_at=pair_time,
            )
        )

    def test_should_refuse_reusing_already_burned_pairing_token(self) -> None:
        service, _, _, _ = _make_pairing_service()
        issued = service.create_pairing_session()
        service.complete_pairing(
            issued.token.challenge_id,
            rpc_domain.PairRequest(device_name="First Phone"),
        )

        with pytest.raises(rpc_domain.PairingUnavailableError):
            service.complete_pairing(
                issued.token.challenge_id,
                rpc_domain.PairRequest(device_name="Second Phone"),
            )

    def test_should_refuse_completing_pairing_with_expired_token(self) -> None:
        start = dt.datetime(2026, 12, 11, 15, 0, tzinfo=UTC)
        service, _, _, clock = _make_pairing_service(now=start)
        issued = service.create_pairing_session(ttl_seconds=60)
        clock.now = start + dt.timedelta(seconds=60)

        with pytest.raises(rpc_domain.PairingUnavailableError):
            service.complete_pairing(
                issued.token.challenge_id,
                rpc_domain.PairRequest(device_name="Late Phone"),
            )


class TestDeviceRevocation:
    def _bundle_with_devices(
        self,
        names_and_ids: list[tuple[str, str]],
    ) -> credentials_domain.SecretsBundle:
        keypair = crypto_adapter.X25519KeyPairGenerator().generate()
        paired_at = dt.datetime(2026, 12, 11, 12, 0, tzinfo=UTC)
        devices = tuple(
            credentials_domain.PairedDevice(
                device_id=device_id,
                name=name,
                shared_secret=bytes([idx + 1] * 32),
                preview_key=bytes([idx + 50] * 32),
                paired_at=paired_at,
                last_seen_at=paired_at,
            )
            for idx, (device_id, name) in enumerate(names_and_ids)
        )
        return credentials_domain.SecretsBundle(keypair=keypair, devices=devices)

    def test_should_revoke_by_unique_name_case_insensitively_and_preserve_others(
        self,
    ) -> None:
        bundle = self._bundle_with_devices(
            [("dev-1", "Work iPhone"), ("dev-2", "Personal Pixel")],
        )
        service, _, _, _ = _make_pairing_service(existing_bundle=bundle)

        revoked = service.revoke_device("work iphone")

        assert revoked.device_id == "dev-1"
        assert [d.device_id for d in service.list_devices()] == ["dev-2"]

    def test_should_raise_ambiguous_error_for_duplicate_names_and_allow_id_revoke(
        self,
    ) -> None:
        bundle = self._bundle_with_devices(
            [("dev-1", "iPhone"), ("dev-2", "iPhone")],
        )
        service, _, _, _ = _make_pairing_service(existing_bundle=bundle)

        with pytest.raises(pairing_domain.AmbiguousDeviceError) as exc_info:
            service.revoke_device("iPhone")
        assert [d.device_id for d in exc_info.value.matches] == ["dev-1", "dev-2"]

        revoked = service.revoke_device("dev-2")
        assert revoked.device_id == "dev-2"
        assert [d.device_id for d in service.list_devices()] == ["dev-1"]

    def test_should_raise_not_found_when_revoking_unknown_or_blank_selector(
        self,
    ) -> None:
        bundle = self._bundle_with_devices([("dev-1", "Work iPhone")])
        service, _, _, _ = _make_pairing_service(existing_bundle=bundle)

        with pytest.raises(pairing_domain.DeviceNotFoundError):
            service.revoke_device("Ghost Phone")
        with pytest.raises(pairing_domain.DeviceNotFoundError):
            service.revoke_device("   ")
