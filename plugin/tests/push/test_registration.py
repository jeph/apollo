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

    async def acknowledge(self, event_id: str) -> None:
        self.acknowledged.append(event_id)

    def connect(self) -> rpc_adapter.PushRpcAdapter:
        return rpc_adapter.PushRpcAdapter(
            rpc.AuthenticatedDevice("phone", "Phone", self.device.pairing_id),
            self.registrations,
            self.acknowledge,
            lambda device_id, event_id: self.left_unread.append((device_id, event_id)),
        )


@pytest.fixture
def harness(tmp_path: pathlib.Path) -> _Harness:
    return _Harness(tmp_path / "secrets.json")


class TestPushRegistration:
    async def test_should_say_which_device_left_an_event_unread(
        self, harness: _Harness
    ) -> None:
        await harness.session.handle_ack(rpc.AckRequest("skipped", is_seen=False))
        assert harness.left_unread == [("phone", "skipped")]
        assert harness.acknowledged == []

    async def test_should_commit_only_the_verified_grant_and_reuse_it_on_reconnect(
        self, harness: _Harness
    ) -> None:
        assert await harness.session.handle_begin_push(_BEGIN) == rpc.BeginPushResponse(
            authorized=False
        )
        assert harness.devices.list_devices() == (harness.device,)
        await harness.session.handle_confirm_push(_CONFIRM)
        registered = harness.devices.list_devices()[0]
        assert registered.push_grant == "opaque-grant"
        assert registered.push_destination is not None
        persisted = harness.path.read_text(encoding="utf-8")
        for secret in (_FID, _ID, _CHALLENGE):
            assert secret not in persisted
            assert secret not in repr(harness.relay.confirmations)
        harness.relay.authorized = True
        reconnect = harness.connect()
        begin = rpc.BeginPushRequest(_FID, "A" * 43)
        assert await reconnect.handle_begin_push(begin) == rpc.BeginPushResponse(
            authorized=True
        )
        assert harness.relay.begins == [
            domain.BeginPush("phone", _FID, _ID, None),
            domain.BeginPush("phone", _FID, begin.request_id, "opaque-grant"),
        ]
        assert harness.relay.confirmations == [
            domain.ConfirmPush("phone", _FID, _ID, _CHALLENGE)
        ]
        await reconnect.handle_clear_push(_CLEAR)
        assert harness.devices.list_devices() == (harness.device,)

    async def test_should_keep_grant_on_relay_failure_but_drop_it_when_rejected(
        self, harness: _Harness
    ) -> None:
        harness.devices.set_push_grant(harness.device, "old", "a" * 22)
        harness.relay.authorized = None
        with pytest.raises(rpc.GatewayUnavailableError):
            await harness.session.handle_begin_push(_BEGIN)
        assert harness.devices.list_devices()[0].push_grant == "old"

        harness.relay.authorized = False
        await harness.session.handle_begin_push(_BEGIN)
        harness.relay.grant = None
        with pytest.raises(rpc.GatewayUnavailableError):
            await harness.session.handle_confirm_push(_CONFIRM)
        assert harness.devices.list_devices() == (harness.device,)

    @pytest.mark.parametrize(
        "stale",
        [
            dataclasses.replace(_CONFIRM, fid="b" * 22),
            dataclasses.replace(_CONFIRM, request_id="A" * 43),
        ],
    )
    async def test_should_bind_the_pending_proof_and_consume_it_once(
        self, harness: _Harness, stale: rpc.ConfirmPushRequest
    ) -> None:
        await harness.session.handle_begin_push(_BEGIN)
        with pytest.raises(rpc.ConflictError):
            await harness.session.handle_confirm_push(stale)
        await harness.session.handle_confirm_push(_CONFIRM)
        with pytest.raises(rpc.ConflictError):
            await harness.session.handle_confirm_push(_CONFIRM)
        assert harness.relay.confirmations == [
            domain.ConfirmPush("phone", _FID, _ID, _CHALLENGE)
        ]

    @pytest.mark.parametrize("phase", ["begin", "confirm"])
    async def test_should_prevent_a_late_reply_from_restoring_a_cleared_grant(
        self, harness: _Harness, phase: str
    ) -> None:
        if phase == "confirm":
            await harness.session.handle_begin_push(_BEGIN)
        harness.relay.delay_next = True
        if phase == "begin":
            task = asyncio.create_task(harness.session.handle_begin_push(_BEGIN))
        else:
            task = asyncio.create_task(harness.session.handle_confirm_push(_CONFIRM))
        await harness.relay.started.wait()
        await harness.connect().handle_clear_push(_CLEAR)
        harness.relay.release.set()

        with pytest.raises(rpc.ConflictError):
            await task
        with pytest.raises(rpc.ConflictError):
            await harness.session.handle_confirm_push(_CONFIRM)
        assert harness.devices.list_devices() == (harness.device,)

    async def test_should_keep_a_newer_registration_when_old_confirmation_finishes_last(
        self, harness: _Harness
    ) -> None:
        await harness.session.handle_begin_push(_BEGIN)
        harness.relay.delay_next = True
        old = asyncio.create_task(harness.session.handle_confirm_push(_CONFIRM))
        await harness.relay.started.wait()
        with pytest.raises(rpc.ConflictError):
            await harness.session.handle_confirm_push(_CONFIRM)
        new = harness.connect()
        harness.relay.grant = "new-grant"
        await new.handle_begin_push(rpc.BeginPushRequest(_FID, "A" * 43))
        await new.handle_confirm_push(
            dataclasses.replace(_CONFIRM, request_id="A" * 43)
        )
        harness.relay.release.set()

        with pytest.raises(rpc.ConflictError):
            await old
        assert harness.devices.list_devices()[0].push_grant == "new-grant"

    async def test_should_not_let_an_older_pairing_reclaim_a_confirmed_installation(
        self, harness: _Harness
    ) -> None:
        replacement = dataclasses.replace(
            harness.device, device_id="new-phone", shared_secret=b"n" * 32
        )
        harness.devices.add_device(replacement)
        new = rpc_adapter.PushRpcAdapter(
            rpc.AuthenticatedDevice("new-phone", "Phone", replacement.pairing_id),
            harness.registrations,
            harness.acknowledge,
            lambda *_: None,
        )
        await harness.session.handle_begin_push(_BEGIN)
        harness.relay.delay_next = True
        old = asyncio.create_task(harness.session.handle_confirm_push(_CONFIRM))
        await harness.relay.started.wait()
        harness.relay.grant = "new-grant"
        await new.handle_begin_push(rpc.BeginPushRequest(_FID, "A" * 43))
        await new.handle_confirm_push(
            dataclasses.replace(_CONFIRM, request_id="A" * 43)
        )
        harness.relay.release.set()

        with pytest.raises(rpc.ConflictError):
            await old
        original, registered = harness.devices.list_devices()
        assert original == harness.device
        assert registered.push_grant == "new-grant"

    async def test_should_ignore_a_stale_begin_reply_after_a_newer_grant_is_confirmed(
        self, harness: _Harness
    ) -> None:
        harness.devices.set_push_grant(harness.device, "previous", _FID)
        harness.relay.delay_next = True
        older = asyncio.create_task(harness.session.handle_begin_push(_BEGIN))
        await harness.relay.started.wait()
        await harness.session.handle_begin_push(rpc.BeginPushRequest(_FID, "A" * 43))
        await harness.session.handle_confirm_push(
            dataclasses.replace(_CONFIRM, request_id="A" * 43)
        )
        harness.relay.release.set()

        with pytest.raises(rpc.ConflictError):
            await older
        assert harness.devices.list_devices()[0].push_grant == "opaque-grant"

    async def test_should_accept_a_challenge_that_arrives_before_the_begin_reply(
        self, harness: _Harness
    ) -> None:
        harness.relay.delay_next = True
        started = asyncio.create_task(harness.session.handle_begin_push(_BEGIN))
        await harness.relay.started.wait()
        confirmation = asyncio.create_task(
            harness.session.handle_confirm_push(_CONFIRM)
        )
        harness.relay.release.set()

        assert await started == rpc.BeginPushResponse(authorized=False)
        await confirmation
        assert harness.devices.list_devices()[0].push_grant == "opaque-grant"

    async def test_should_not_carry_authorization_or_acknowledgements_to_a_new_pairing(
        self, harness: _Harness
    ) -> None:
        await harness.session.handle_begin_push(_BEGIN)
        harness.relay.delay_next = True
        old = asyncio.create_task(harness.session.handle_confirm_push(_CONFIRM))
        await harness.relay.started.wait()
        harness.devices.revoke_device("phone")
        replacement = dataclasses.replace(harness.device, shared_secret=b"n" * 32)
        harness.devices.add_device(replacement)
        harness.relay.release.set()

        with pytest.raises(rpc.UnauthorizedError):
            await old
        with pytest.raises(rpc.UnauthorizedError):
            await harness.session.handle_begin_push(_BEGIN)
        with pytest.raises(rpc.UnauthorizedError):
            await harness.session.handle_clear_push(_CLEAR)
        with pytest.raises(rpc.UnauthorizedError):
            await harness.session.handle_ack(rpc.AckRequest("event"))
        assert harness.acknowledged == []
        assert harness.devices.list_devices() == (replacement,)
