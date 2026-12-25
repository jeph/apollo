from __future__ import annotations

import dataclasses
import datetime as dt
from typing import TYPE_CHECKING, Protocol
from urllib import parse as urllib_parse

from apollo_plugin.credentials import domain as credentials_domain
from apollo_plugin.rpc import domain as rpc_domain
from apollo_plugin.shared import base64url

if TYPE_CHECKING:
    from collections.abc import Callable

    from apollo_plugin.relay import domain as relay_domain

PAIRING_URI_SCHEME = "apollo"
PAIRING_URI_HOST = "pair"
PAIRING_CODE_VERSION = 1

DEFAULT_PAIRING_TTL_SECONDS = 300
MIN_PAIRING_TTL_SECONDS = 30
MAX_PAIRING_TTL_SECONDS = 900

CHALLENGE_ID_BYTE_LENGTH = 16
DEVICE_ID_BYTE_LENGTH = 16

_PARAM_VERSION = "v"
_PARAM_RELAY = "relay"
_PARAM_MAILBOX = "mailbox"
_PARAM_PUBLIC_KEY = "pk"
_PARAM_PSK = "psk"
_PARAM_CHALLENGE = "challenge"
_PARAM_RELAY_ACCESS = "relay_password"
_MAX_DEVICE_ID_ATTEMPTS = 4


class PairingError(Exception):
    pass


class RelayNotConfiguredError(PairingError):
    def __init__(self) -> None:
        super().__init__(
            "Apollo relay URL is not configured. "
            "Set APOLLO_RELAY_URL or configure relay_url before pairing."
        )


class PairingTokenStoreError(ValueError):
    pass


class DeviceNotFoundError(PairingError):
    def __init__(self, selector: str) -> None:
        self.selector = selector
        super().__init__(f"no paired device matching {selector!r}")


class AmbiguousDeviceError(PairingError):
    def __init__(
        self,
        selector: str,
        matches: tuple[credentials_domain.PairedDevice, ...],
    ) -> None:
        self.selector = selector
        self.matches = matches
        ids = ", ".join(device.device_id for device in matches)
        super().__init__(
            f"multiple paired devices match {selector!r}; "
            f"revoke by device ID instead: {ids}"
        )


@dataclasses.dataclass(frozen=True)
class PairingToken:
    challenge_id: str
    pairing_secret: bytes
    expires_at: dt.datetime

    def __post_init__(self) -> None:
        if not self.challenge_id.strip():
            msg = "challenge_id must not be empty"
            raise ValueError(msg)
        credentials_domain.require_key_length(
            credentials_domain.KeyField.PAIRING_PSK,
            self.pairing_secret,
        )
        if self.expires_at.tzinfo is None:
            msg = "expires_at must be timezone-aware"
            raise ValueError(msg)

    def is_expired(self, now: dt.datetime) -> bool:
        return now >= self.expires_at


@dataclasses.dataclass(frozen=True)
class PairingPayload:
    relay_url: str
    mailbox_id: str
    public_key: bytes
    pairing_secret: bytes
    challenge_id: str
    relay_password: str | None = dataclasses.field(default=None, repr=False)

    def encode_code(self) -> str:
        params = [
            (_PARAM_VERSION, str(PAIRING_CODE_VERSION)),
            (_PARAM_RELAY, self.relay_url),
            (_PARAM_MAILBOX, self.mailbox_id),
            (_PARAM_PUBLIC_KEY, base64url.encode_nopad(self.public_key)),
            (_PARAM_PSK, base64url.encode_nopad(self.pairing_secret)),
            (_PARAM_CHALLENGE, self.challenge_id),
        ]
        if self.relay_password is not None:
            params.append((_PARAM_RELAY_ACCESS, self.relay_password))
        query = urllib_parse.urlencode(params, quote_via=urllib_parse.quote)
        return f"{PAIRING_URI_SCHEME}://{PAIRING_URI_HOST}?{query}"


@dataclasses.dataclass(frozen=True)
class IssuedPairingSession:
    token: PairingToken
    payload: PairingPayload
    public_key_fingerprint: str
    ttl_seconds: int

    @property
    def pairing_code(self) -> str:
        return self.payload.encode_code()


class PairingTokenStore(Protocol):
    def save(self, token: PairingToken) -> None: ...

    def load(self) -> PairingToken | None: ...

    def consume(self, challenge_id: str, now: dt.datetime) -> PairingToken | None: ...


class RandomBytesGenerator(Protocol):
    def token_bytes(self, nbytes: int) -> bytes: ...


class QrCodeRenderer(Protocol):
    def render_terminal(self, data: str) -> str: ...


class _TokenBoundPairHandler:
    def __init__(self, service: PairingService, challenge_id: str) -> None:
        self._service = service
        self._challenge_id = challenge_id

    async def handle_pair(
        self,
        request: rpc_domain.PairRequest,
    ) -> rpc_domain.PairResponse:
        return self._service.complete_pairing(self._challenge_id, request)


class PairingService:
    def __init__(
        self,
        *,
        secrets_service: credentials_domain.SecretsService,
        token_store: PairingTokenStore,
        clock: Callable[[], dt.datetime],
        random_bytes: RandomBytesGenerator,
        relay_resolver: Callable[[], relay_domain.RelayConfig | None],
    ) -> None:
        self._secrets_service = secrets_service
        self._token_store = token_store
        self._clock = clock
        self._random_bytes = random_bytes
        self._relay_resolver = relay_resolver

    def create_pairing_session(
        self,
        *,
        ttl_seconds: int = DEFAULT_PAIRING_TTL_SECONDS,
    ) -> IssuedPairingSession:
        if not MIN_PAIRING_TTL_SECONDS <= ttl_seconds <= MAX_PAIRING_TTL_SECONDS:
            msg = (
                f"ttl_seconds must be between {MIN_PAIRING_TTL_SECONDS} "
                f"and {MAX_PAIRING_TTL_SECONDS}, got {ttl_seconds}"
            )
            raise ValueError(msg)

        relay = self._relay_resolver()
        if relay is None:
            raise RelayNotConfiguredError

        keypair = self._secrets_service.ensure_identity()
        now = self._clock()
        token = PairingToken(
            challenge_id=base64url.encode_nopad(
                self._random_bytes.token_bytes(CHALLENGE_ID_BYTE_LENGTH),
            ),
            pairing_secret=self._random_bytes.token_bytes(
                credentials_domain.KEY_BYTE_LENGTH,
            ),
            expires_at=now + dt.timedelta(seconds=ttl_seconds),
        )
        self._token_store.save(token)

        payload = PairingPayload(
            relay_url=relay.relay_url,
            mailbox_id=keypair.mailbox_id,
            public_key=keypair.public_key,
            pairing_secret=token.pairing_secret,
            challenge_id=token.challenge_id,
            relay_password=relay.relay_password,
        )
        return IssuedPairingSession(
            token=token,
            payload=payload,
            public_key_fingerprint=keypair.fingerprint,
            ttl_seconds=ttl_seconds,
        )

    def active_token(self) -> PairingToken | None:
        token = self._token_store.load()
        if token is None or token.is_expired(self._clock()):
            return None
        return token

    def active_challenge(self) -> rpc_domain.ActivePairingChallenge | None:
        token = self.active_token()
        if token is None:
            return None
        return rpc_domain.ActivePairingChallenge(
            challenge_id=token.challenge_id,
            psk=token.pairing_secret,
            pair_handler=_TokenBoundPairHandler(self, token.challenge_id),
        )

    def complete_pairing(
        self,
        challenge_id: str,
        request: rpc_domain.PairRequest,
    ) -> rpc_domain.PairResponse:
        now = self._clock()
        consumed = self._token_store.consume(challenge_id, now)
        if consumed is None:
            msg = "pairing code is expired or already used"
            raise rpc_domain.PairingUnavailableError(msg)

        device_secret = self._random_bytes.token_bytes(
            credentials_domain.KEY_BYTE_LENGTH,
        )
        preview_key = self._random_bytes.token_bytes(
            credentials_domain.KEY_BYTE_LENGTH,
        )
        device = self._persist_new_device(
            name=request.device_name,
            device_secret=device_secret,
            preview_key=preview_key,
            paired_at=now,
        )
        return rpc_domain.PairResponse(
            device_id=device.device_id,
            device_secret=base64url.encode_padded(device_secret),
            preview_key=base64url.encode_padded(preview_key),
        )

    def list_devices(self) -> tuple[credentials_domain.PairedDevice, ...]:
        return self._secrets_service.list_devices()

    def revoke_device(self, selector: str) -> credentials_domain.PairedDevice:
        normalized = selector.strip()
        if not normalized:
            raise DeviceNotFoundError(selector)

        devices = self._secrets_service.list_devices()
        matched = _match_device(devices, normalized)
        if matched is None:
            raise DeviceNotFoundError(normalized)

        self._secrets_service.revoke_device(matched.device_id)
        return matched

    def _persist_new_device(
        self,
        *,
        name: str,
        device_secret: bytes,
        preview_key: bytes,
        paired_at: dt.datetime,
    ) -> credentials_domain.PairedDevice:
        for _ in range(_MAX_DEVICE_ID_ATTEMPTS):
            device_id = base64url.encode_nopad(
                self._random_bytes.token_bytes(DEVICE_ID_BYTE_LENGTH),
            )
            device = credentials_domain.PairedDevice(
                device_id=device_id,
                name=name,
                shared_secret=device_secret,
                preview_key=preview_key,
                paired_at=paired_at,
                last_seen_at=paired_at,
            )
            try:
                self._secrets_service.add_device(device)
            except credentials_domain.DuplicateDeviceError:
                continue
            return device
        msg = "failed to allocate a unique device_id"
        raise PairingError(msg)


def _unique_match(
    matches: tuple[credentials_domain.PairedDevice, ...],
    selector: str,
) -> credentials_domain.PairedDevice | None:
    if not matches:
        return None
    if len(matches) == 1:
        return matches[0]
    raise AmbiguousDeviceError(selector, matches)


def _match_device(
    devices: tuple[credentials_domain.PairedDevice, ...],
    selector: str,
) -> credentials_domain.PairedDevice | None:
    for device in devices:
        if device.device_id == selector:
            return device

    exact = _unique_match(
        tuple(device for device in devices if device.name == selector),
        selector,
    )
    if exact is not None:
        return exact

    lowered = selector.casefold()
    return _unique_match(
        tuple(device for device in devices if device.name.casefold() == lowered),
        selector,
    )
