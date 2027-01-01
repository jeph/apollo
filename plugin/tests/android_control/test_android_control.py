from __future__ import annotations

import asyncio
import dataclasses
import itertools
import json
from typing import Any

import pytest

from apollo_plugin.android_control import domain, rpc_adapter, service
from apollo_plugin.chat import event_broadcaster
from apollo_plugin.rpc import domain as rpc_domain
from apollo_plugin.rpc import jsonrpc_adapter
from apollo_plugin.screen import domain as screen_domain
from apollo_plugin.screen import rpc_adapter as screen_rpc
from apollo_plugin.shared import session_requests

_SHOWING_TRIP = rpc_domain.SessionVisibility(screen_conversation_id="trip")
_CONTROLLING_TRIP = dataclasses.replace(_SHOWING_TRIP, can_control_android=True)
_GO_BACK = domain.PressKey(domain.AndroidKey.BACK)
_OPEN_MAPS = domain.OpenApp("Karten 🗺")


class _DeviceChannel:
    def __init__(self) -> None:
        self.received: asyncio.Queue[dict[str, object]] = asyncio.Queue()

    async def send_message(self, payload: bytes) -> None:
        self.received.put_nowait(json.loads(payload))

    async def recv_message(self) -> bytes | None:
        return None

    async def close(self) -> None:
        pass


@dataclasses.dataclass(frozen=True)
class _Device:
    channel: _DeviceChannel
    session: jsonrpc_adapter.JsonRpcNoiseSession

    async def report(self, **params: object) -> None:
        await self._answer("report_android_action", params)

    async def share(self, **params: object) -> None:
        await self._answer("share_screen", params)

    async def next_request(self) -> str:
        async with asyncio.timeout(5):
            event: dict[str, Any] = await self.channel.received.get()
        return str(event["params"]["request_id"])

    async def _answer(self, method: str, params: dict[str, object]) -> None:
        call = {"jsonrpc": "2.0", "id": 1, "method": method}
        reply = await self.session.handle_raw_message(
            json.dumps({**call, "params": params}).encode()
        )
        assert reply is not None
        assert json.loads(reply) == {"jsonrpc": "2.0", "id": 1, "result": {}}


class _Gateway:
    def __init__(self, timeout_seconds: float = 5) -> None:
        self.hub = event_broadcaster.SessionEventHub()
        action_ids = itertools.count(1)
        look_ids = itertools.count(1)
        queue = session_requests.RequestQueue()
        no_attachments: Any = None
        self.screens = screen_domain.ScreenService(
            requester=screen_rpc.HubScreenRequester(self.hub),
            queue=queue,
            attachments=no_attachments,
            next_id=lambda: f"look-{next(look_ids)}",
            timeout_seconds=timeout_seconds,
        )
        self.hub.add_observer(self.screens, lambda shown: shown.screen_conversation_id)
        self.android_control = service.AndroidControlService(
            sender=rpc_adapter.HubActionSender(self.hub),
            queue=queue,
            next_id=lambda: f"action-{next(action_ids)}",
            timeout_seconds=timeout_seconds,
        )
        self.hub.add_observer(
            self.android_control, lambda shown: shown.controlled_conversation_id
        )

    async def act(self, action: domain.Action) -> domain.Report:
        return await self.android_control.act(
            "trip", action, session_requests.SendPermit()
        )

    async def connect(self, visibility: rpc_domain.SessionVisibility) -> _Device:
        channel = _DeviceChannel()
        session = jsonrpc_adapter.JsonRpcNoiseSession(
            channel,
            rpc_domain.RpcHandlers(
                report_android_action=rpc_adapter.AndroidRpcAdapter(
                    self.android_control
                ).handle_report_android_action,
                share_screen=screen_rpc.ScreenRpcAdapter(
                    self.screens
                ).handle_share_screen,
            ),
        )
        await self.hub.register(session)
        await self.hub.set_visibility(session, visibility)
        return _Device(channel, session)


def _failed(error: domain.AndroidControlError) -> domain.Report:
    return domain.Report(error=error)


class TestActionRouting:
    async def test_should_send_the_action_only_to_the_device_that_offers_control(
        self,
    ) -> None:
        gateway = _Gateway()
        device = await gateway.connect(_CONTROLLING_TRIP)
        screen_only = await gateway.connect(_SHOWING_TRIP)
        other_chat = await gateway.connect(
            rpc_domain.SessionVisibility(
                screen_conversation_id="work", can_control_android=True
            )
        )

        action = asyncio.create_task(gateway.act(_OPEN_MAPS))

        assert await device.channel.received.get() == {
            "jsonrpc": "2.0",
            "method": "android_action",
            "params": {
                "request_id": "action-1",
                "conversation_id": "trip",
                "action": {"kind": "open_app", "app": "Karten 🗺"},
            },
        }
        await device.report(
            request_id="action-1",
            app="Karten 🗺",
            target="Suche 重庆",
            elements='[1] text field "Suche 重庆"',
        )
        assert await action == domain.Report(
            app="Karten 🗺",
            target="Suche 重庆",
            elements='[1] text field "Suche 重庆"',
        )
        assert screen_only.channel.received.empty()
        assert other_chat.channel.received.empty()

    @pytest.mark.parametrize(
        "visibility",
        [
            pytest.param(_SHOWING_TRIP, id="screen without control"),
            pytest.param(
                rpc_domain.SessionVisibility(
                    frozenset({"trip"}), can_control_android=True
                ),
                id="chat open in the app",
            ),
        ],
    )
    async def test_should_be_unavailable_when_no_device_offers_control_of_the_chat(
        self, visibility: rpc_domain.SessionVisibility
    ) -> None:
        gateway = _Gateway()
        device = await gateway.connect(visibility)

        report = await gateway.act(_GO_BACK)

        assert report == _failed(domain.AndroidControlError.UNAVAILABLE)
        assert device.channel.received.empty()


class TestActionReports:
    async def test_should_match_each_answer_to_its_own_action(self) -> None:
        gateway = _Gateway()
        device = await gateway.connect(_CONTROLLING_TRIP)

        first = asyncio.create_task(gateway.act(_OPEN_MAPS))
        await device.channel.received.get()
        await device.report(request_id="action-1", app="Maps")
        first_report = await first
        second = asyncio.create_task(gateway.act(_GO_BACK))
        await device.channel.received.get()
        await device.report(
            request_id="action-2", app="Mail", error="stale", detail="Now: Archive"
        )

        assert [first_report, await second] == [
            domain.Report(app="Maps"),
            domain.Report(
                app="Mail",
                error=domain.AndroidControlError.STALE,
                detail="Now: Archive",
            ),
        ]

    async def test_should_ignore_an_answer_from_a_device_that_was_not_asked(
        self,
    ) -> None:
        gateway = _Gateway()
        other = await gateway.connect(_CONTROLLING_TRIP)
        asked = await gateway.connect(_CONTROLLING_TRIP)
        action = asyncio.create_task(gateway.act(_GO_BACK))
        await asked.channel.received.get()

        await other.report(request_id="action-1", app="Other")
        await asked.report(request_id="action-1", app="Asked")

        assert await action == domain.Report(app="Asked")

    async def test_should_accept_one_answer_per_action(self) -> None:
        gateway = _Gateway()
        device = await gateway.connect(_CONTROLLING_TRIP)
        action = asyncio.create_task(gateway.act(_GO_BACK))
        await device.channel.received.get()

        await device.report(request_id="action-9")
        await device.report(request_id="action-1", error="forbidden")
        await device.report(request_id="action-1")
        report = await action
        await device.report(request_id="action-1")

        assert report == _failed(domain.AndroidControlError.FORBIDDEN)

    async def test_should_time_out_and_ignore_a_late_answer(self) -> None:
        gateway = _Gateway(timeout_seconds=0.01)
        device = await gateway.connect(_CONTROLLING_TRIP)

        report = await gateway.act(_GO_BACK)
        await device.report(request_id="action-1")

        assert report == _failed(domain.AndroidControlError.TIMED_OUT)


class TestWaitingTurns:
    async def test_should_send_looks_and_actions_one_after_the_other(self) -> None:
        gateway = _Gateway()
        device = await gateway.connect(_CONTROLLING_TRIP)
        first = asyncio.create_task(gateway.act(_OPEN_MAPS))
        look = asyncio.create_task(gateway.screens.look("trip", picture=False))
        last = asyncio.create_task(gateway.act(_GO_BACK))

        assert await device.next_request() == "action-1"
        await asyncio.sleep(0.01)
        assert device.channel.received.empty()
        await device.report(request_id="action-1", app="Maps")
        assert await device.next_request() == "look-1"
        await asyncio.sleep(0.01)
        assert device.channel.received.empty()
        await device.share(request_id="look-1", app="Maps", elements="[1] map")
        assert await device.next_request() == "action-2"
        await device.report(request_id="action-2", app="Mail")

        assert (await first, await look, await last) == (
            domain.Report(app="Maps"),
            screen_domain.ElementList("Maps", "[1] map"),
            domain.Report(app="Mail"),
        )

    async def test_should_start_each_timeout_when_its_request_is_sent(self) -> None:
        gateway = _Gateway(timeout_seconds=0.4)
        device = await gateway.connect(_CONTROLLING_TRIP)
        unanswered = asyncio.create_task(gateway.act(_OPEN_MAPS))
        look = asyncio.create_task(gateway.screens.look("trip"))
        action = asyncio.create_task(gateway.act(_GO_BACK))

        assert await unanswered == _failed(domain.AndroidControlError.TIMED_OUT)
        assert await device.next_request() == "action-1"
        assert await device.next_request() == "look-1"
        await device.share(request_id="look-1", error="blocked")
        assert await device.next_request() == "action-2"
        await device.report(request_id="action-2", app="Mail")

        assert await look == screen_domain.Failure(screen_domain.FailureReason.BLOCKED)
        assert await action == domain.Report(app="Mail")

    @pytest.mark.parametrize("error", ["closed", "stopped"])
    async def test_should_still_send_the_next_action_after_the_user_ended_one(
        self, error: str
    ) -> None:
        gateway = _Gateway()
        device = await gateway.connect(_CONTROLLING_TRIP)
        ended = asyncio.create_task(gateway.act(_OPEN_MAPS))
        following = asyncio.create_task(gateway.act(_GO_BACK))

        await device.next_request()
        await device.report(request_id="action-1", error=error)
        assert await device.next_request() == "action-2"
        await device.report(request_id="action-2", app="Mail")

        assert await ended == _failed(domain.AndroidControlError(error))
        assert await following == domain.Report(app="Mail")

    async def test_should_not_block_waiting_requests_when_the_device_disconnects(
        self,
    ) -> None:
        gateway = _Gateway()
        device = await gateway.connect(_CONTROLLING_TRIP)
        sent = asyncio.create_task(gateway.act(_OPEN_MAPS))
        action = asyncio.create_task(gateway.act(_GO_BACK))
        look = asyncio.create_task(gateway.screens.look("trip"))
        await device.next_request()

        gateway.hub.unregister(device.session)

        async with asyncio.timeout(1):
            assert await sent == _failed(domain.AndroidControlError.DISCONNECTED)
            assert await action == _failed(domain.AndroidControlError.UNAVAILABLE)
            assert await look == screen_domain.Failure(
                screen_domain.FailureReason.UNAVAILABLE
            )

    async def test_should_not_hold_up_another_device_with_another_chat(self) -> None:
        gateway = _Gateway()
        await gateway.connect(_CONTROLLING_TRIP)
        other = await gateway.connect(
            rpc_domain.SessionVisibility(screen_conversation_id="work")
        )
        unanswered = asyncio.create_task(gateway.act(_GO_BACK))
        look = asyncio.create_task(gateway.screens.look("work"))

        assert await other.next_request() == "look-1"
        await other.share(request_id="look-1", error="blocked")

        assert await look == screen_domain.Failure(screen_domain.FailureReason.BLOCKED)
        assert not unanswered.done()
        unanswered.cancel()


class TestEndedControl:
    @pytest.mark.parametrize(
        "visibility",
        [
            pytest.param(rpc_domain.SessionVisibility(), id="assistant closed"),
            pytest.param(_SHOWING_TRIP, id="only control turned off"),
            pytest.param(
                dataclasses.replace(_CONTROLLING_TRIP, screen_conversation_id="work"),
                id="switched chat",
            ),
        ],
    )
    async def test_should_not_know_the_outcome_when_control_ends_without_an_answer(
        self, visibility: rpc_domain.SessionVisibility
    ) -> None:
        gateway = _Gateway()
        device = await gateway.connect(_CONTROLLING_TRIP)
        action = asyncio.create_task(gateway.act(_GO_BACK))
        await device.channel.received.get()

        await gateway.hub.set_visibility(device.session, visibility)
        await device.report(request_id="action-1")

        assert await action == _failed(domain.AndroidControlError.INTERRUPTED)

    async def test_should_keep_an_answer_sent_just_before_control_is_withdrawn(
        self,
    ) -> None:
        gateway = _Gateway()
        device = await gateway.connect(_CONTROLLING_TRIP)
        action = asyncio.create_task(gateway.act(_GO_BACK))
        await device.channel.received.get()

        await device.report(request_id="action-1", app="Maps", error="closed")
        await gateway.hub.set_visibility(device.session, rpc_domain.SessionVisibility())
        gateway.hub.unregister(device.session)

        assert await action == domain.Report(
            app="Maps", error=domain.AndroidControlError.CLOSED
        )

    async def test_should_keep_waiting_while_the_device_still_offers_control(
        self,
    ) -> None:
        gateway = _Gateway()
        device = await gateway.connect(_CONTROLLING_TRIP)
        action = asyncio.create_task(gateway.act(_GO_BACK))
        await device.channel.received.get()

        await gateway.hub.set_visibility(
            device.session,
            dataclasses.replace(_CONTROLLING_TRIP, previews=frozenset({"work"})),
        )
        await device.report(request_id="action-1", app="Maps")

        assert await action == domain.Report(app="Maps")

    async def test_should_end_as_disconnected_only_when_the_asked_device_disconnects(
        self,
    ) -> None:
        gateway = _Gateway()
        bystander = await gateway.connect(_CONTROLLING_TRIP)
        device = await gateway.connect(_CONTROLLING_TRIP)
        action = asyncio.create_task(gateway.act(_GO_BACK))
        await device.channel.received.get()

        gateway.hub.unregister(bystander.session)
        await asyncio.sleep(0)
        assert not action.done()
        gateway.hub.unregister(device.session)

        assert await action == _failed(domain.AndroidControlError.DISCONNECTED)
