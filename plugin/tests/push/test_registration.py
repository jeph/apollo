from __future__ import annotations

import asyncio
import dataclasses
import datetime as dt
from typing import TYPE_CHECKING

import pytest

from apollo_plugin.credentials import crypto_adapter, file_store
from apollo_plugin.credentials import domain as credentials
from apollo_plugin.push import domain, registration, rpc_adapter
from apollo_plugin.rpc import domain as rpc

if TYPE_CHECKING:
    import pathlib

_FID = "c1234567890123456789-_"
_ID = "r" * 42 + "A"
_CHALLENGE = "x" * 42 + "8"
_BEGIN = rpc.BeginPushRequest(_FID, _ID)
_CONFIRM = rpc.ConfirmPushRequest(_FID, _ID, _CHALLENGE)
_CLEAR = rpc.ClearPushRequest()


class _Issuer:
    def __init__(self) -> None:
        self.begins: list[domain.BeginPush] = []
        self.confirmations: list[domain.ConfirmPush] = []
        self.authorized: bool | None = False
        self.grant: str | None = "opaque-grant"
        self.started = asyncio.Event()
        self.release = asyncio.Event()
        self.delay_next = False

    async def _delay(self) -> None:
        if self.delay_next:
            self.delay_next = False
            self.started.set()
            await self.release.wait()

    async def begin_push(self, push: domain.BeginPush) -> bool | None:
        self.begins.append(push)
        result = self.authorized
        await self._delay()
        return result

    async def confirm_push(self, push: domain.ConfirmPush) -> str | None:
        self.confirmations.append(push)
        result = self.grant
        await self._delay()
        return result


class _Harness:
    def __init__(self, path: pathlib.Path) -> None:
        self.path = path
        generator = crypto_adapter.X25519KeyPairGenerator()
        store = file_store.FileSecretsRepository(path, generator)
        now = dt.datetime(2026, 12, 10, tzinfo=dt.UTC)
        self.devices = credentials.SecretsService(
            store, generator, lambda: now, lock=store.lock
        )
        self.device = credentials.PairedDevice(
            "phone", "Phone", bytes(32), b"p" * 32, paired_at=now, last_seen_at=now
        )
        self.devices.add_device(self.device)
        self.relay = _Issuer()
        self.registrations = registration.RegistrationService(
            self.devices, lambda: self.relay
        )
        self.acknowledged: list[str] = []
        self.left_unread: list[tuple[str, str]] = []
        self.session = self.connect()

    def connect(self) -> rpc_adapter.PushRpcAdapter:
        return rpc_adapter.PushRpcAdapter(
            rpc.AuthenticatedDevice("phone", "Phone", self.device.pairing_id),
            self.registrations,
            self.acknowledged.append,
            lambda device_id, event_id: self.left_unread.append((device_id, event_id)),
        )


@pytest.fixture
def phone(tmp_path: pathlib.Path) -> _Harness:
    return _Harness(tmp_path / "secrets.json")


class TestPushRegistration:
    def test_should_say_which_phone_left_an_event_unread(self, phone: _Harness) -> None:
        async def scenario() -> None:
            assert (
                await phone.session.handle_ack(rpc.AckRequest("skipped", is_seen=False))
                == rpc.AckResponse()
            )
            assert phone.left_unread == [("phone", "skipped")]
            assert phone.acknowledged == []

        asyncio.run(scenario())

    def test_should_commit_only_the_verified_grant_and_reuse_it_on_reconnect(
        self, phone: _Harness
    ) -> None:
        async def scenario() -> None:
            assert await phone.session.handle_begin_push(
                _BEGIN
            ) == rpc.BeginPushResponse(authorized=False)
            assert phone.devices.list_devices() == (phone.device,)
            assert (
                await phone.session.handle_confirm_push(_CONFIRM)
                == rpc.ConfirmPushResponse()
            )
            registered = phone.devices.list_devices()[0]
            assert registered.push_grant == "opaque-grant"
            assert registered.push_destination is not None
            persisted = phone.path.read_text(encoding="utf-8")
            for secret in (_FID, _ID, _CHALLENGE):
                assert secret not in persisted
                assert secret not in repr(phone.relay.confirmations)
            phone.relay.authorized = True
            reconnect = phone.connect()
            begin = rpc.BeginPushRequest(_FID, "A" * 43)
            assert await reconnect.handle_begin_push(begin) == rpc.BeginPushResponse(
                authorized=True
            )
            assert phone.relay.begins == [
                domain.BeginPush("phone", _FID, _ID, None),
                domain.BeginPush("phone", _FID, begin.request_id, "opaque-grant"),
            ]
            assert phone.relay.confirmations == [
                domain.ConfirmPush("phone", _FID, _ID, _CHALLENGE)
            ]
            assert await reconnect.handle_clear_push(_CLEAR) == rpc.ClearPushResponse()
            assert phone.devices.list_devices() == (phone.device,)

        asyncio.run(scenario())

    def test_should_keep_existing_grant_on_relay_failure_but_drop_it_when_rejected(
        self, phone: _Harness
    ) -> None:
        async def scenario() -> None:
            phone.devices.set_push_grant(phone.device, "old", "a" * 22)
            phone.relay.authorized = None
            with pytest.raises(rpc.GatewayUnavailableError):
                await phone.session.handle_begin_push(_BEGIN)
            assert phone.devices.list_devices()[0].push_grant == "old"

            phone.relay.authorized = False
            await phone.session.handle_begin_push(_BEGIN)
            phone.relay.grant = None
            with pytest.raises(rpc.GatewayUnavailableError):
                await phone.session.handle_confirm_push(_CONFIRM)
            assert phone.devices.list_devices() == (phone.device,)

        asyncio.run(scenario())

    @pytest.mark.parametrize(
        "stale",
        [
            dataclasses.replace(_CONFIRM, fid="b" * 22),
            dataclasses.replace(_CONFIRM, request_id="A" * 43),
        ],
    )
    def test_should_bind_the_pending_proof_and_consume_it_once(
        self, phone: _Harness, stale: rpc.ConfirmPushRequest
    ) -> None:
        async def scenario() -> None:
            await phone.session.handle_begin_push(_BEGIN)
            with pytest.raises(rpc.ConflictError):
                await phone.session.handle_confirm_push(stale)
            await phone.session.handle_confirm_push(_CONFIRM)
            with pytest.raises(rpc.ConflictError):
                await phone.session.handle_confirm_push(_CONFIRM)
            assert phone.relay.confirmations == [
                domain.ConfirmPush("phone", _FID, _ID, _CHALLENGE)
            ]

        asyncio.run(scenario())

    @pytest.mark.parametrize("phase", ["begin", "confirm"])
    def test_should_prevent_a_late_reply_from_restoring_a_cleared_grant(
        self, phone: _Harness, phase: str
    ) -> None:
        async def scenario() -> None:
            if phase == "confirm":
                await phone.session.handle_begin_push(_BEGIN)
            phone.relay.delay_next = True
            if phase == "begin":
                task = asyncio.create_task(phone.session.handle_begin_push(_BEGIN))
            else:
                task = asyncio.create_task(phone.session.handle_confirm_push(_CONFIRM))
            await phone.relay.started.wait()
            await phone.connect().handle_clear_push(_CLEAR)
            phone.relay.release.set()

            with pytest.raises(rpc.ConflictError):
                await task
            with pytest.raises(rpc.ConflictError):
                await phone.session.handle_confirm_push(_CONFIRM)
            assert phone.devices.list_devices() == (phone.device,)

        asyncio.run(scenario())

    def test_should_preserve_a_newer_registration_when_old_confirmation_finishes_last(
        self, phone: _Harness
    ) -> None:
        async def scenario() -> None:
            await phone.session.handle_begin_push(_BEGIN)
            phone.relay.delay_next = True
            old = asyncio.create_task(phone.session.handle_confirm_push(_CONFIRM))
            await phone.relay.started.wait()
            with pytest.raises(rpc.ConflictError):
                await phone.session.handle_confirm_push(_CONFIRM)
            new = phone.connect()
            phone.relay.grant = "new-grant"
            await new.handle_begin_push(rpc.BeginPushRequest(_FID, "A" * 43))
            await new.handle_confirm_push(
                dataclasses.replace(_CONFIRM, request_id="A" * 43)
            )
            phone.relay.release.set()

            with pytest.raises(rpc.ConflictError):
                await old
            assert phone.devices.list_devices()[0].push_grant == "new-grant"

        asyncio.run(scenario())

    def test_should_not_let_an_older_pairing_reclaim_a_confirmed_installation(
        self, phone: _Harness
    ) -> None:
        async def scenario() -> None:
            replacement = dataclasses.replace(
                phone.device, device_id="new-phone", shared_secret=b"n" * 32
            )
            phone.devices.add_device(replacement)
            new = rpc_adapter.PushRpcAdapter(
                rpc.AuthenticatedDevice("new-phone", "Phone", replacement.pairing_id),
                phone.registrations,
                phone.acknowledged.append,
                lambda *_: None,
            )
            await phone.session.handle_begin_push(_BEGIN)
            phone.relay.delay_next = True
            old = asyncio.create_task(phone.session.handle_confirm_push(_CONFIRM))
            await phone.relay.started.wait()
            phone.relay.grant = "new-grant"
            await new.handle_begin_push(rpc.BeginPushRequest(_FID, "A" * 43))
            await new.handle_confirm_push(
                dataclasses.replace(_CONFIRM, request_id="A" * 43)
            )
            phone.relay.release.set()

            with pytest.raises(rpc.ConflictError):
                await old
            original, registered = phone.devices.list_devices()
            assert original == phone.device
            assert registered.push_grant == "new-grant"

        asyncio.run(scenario())

    def test_should_ignore_a_stale_begin_reply_after_a_newer_grant_is_confirmed(
        self, phone: _Harness
    ) -> None:
        async def scenario() -> None:
            phone.devices.set_push_grant(phone.device, "previous", _FID)
            phone.relay.delay_next = True
            older = asyncio.create_task(phone.session.handle_begin_push(_BEGIN))
            await phone.relay.started.wait()
            await phone.session.handle_begin_push(rpc.BeginPushRequest(_FID, "A" * 43))
            await phone.session.handle_confirm_push(
                dataclasses.replace(_CONFIRM, request_id="A" * 43)
            )
            phone.relay.release.set()

            with pytest.raises(rpc.ConflictError):
                await older
            assert phone.devices.list_devices()[0].push_grant == "opaque-grant"

        asyncio.run(scenario())

    def test_should_accept_a_challenge_that_arrives_before_the_begin_reply(
        self, phone: _Harness
    ) -> None:
        async def scenario() -> None:
            phone.relay.delay_next = True
            started = asyncio.create_task(phone.session.handle_begin_push(_BEGIN))
            await phone.relay.started.wait()
            confirmation = asyncio.create_task(
                phone.session.handle_confirm_push(_CONFIRM)
            )
            phone.relay.release.set()

            assert await started == rpc.BeginPushResponse(authorized=False)
            assert await confirmation == rpc.ConfirmPushResponse()
            assert phone.devices.list_devices()[0].push_grant == "opaque-grant"

        asyncio.run(scenario())

    def test_should_not_transfer_authorization_or_acknowledgements_to_a_new_pairing(
        self, phone: _Harness
    ) -> None:
        async def scenario() -> None:
            await phone.session.handle_begin_push(_BEGIN)
            phone.relay.delay_next = True
            old = asyncio.create_task(phone.session.handle_confirm_push(_CONFIRM))
            await phone.relay.started.wait()
            phone.devices.revoke_device("phone")
            replacement = dataclasses.replace(phone.device, shared_secret=b"n" * 32)
            phone.devices.add_device(replacement)
            phone.relay.release.set()

            with pytest.raises(rpc.UnauthorizedError):
                await old
            with pytest.raises(rpc.UnauthorizedError):
                await phone.session.handle_begin_push(_BEGIN)
            with pytest.raises(rpc.UnauthorizedError):
                await phone.session.handle_clear_push(_CLEAR)
            with pytest.raises(rpc.UnauthorizedError):
                await phone.session.handle_ack(rpc.AckRequest("event"))
            assert phone.acknowledged == []
            assert phone.devices.list_devices() == (replacement,)

        asyncio.run(scenario())
