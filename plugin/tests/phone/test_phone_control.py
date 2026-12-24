from __future__ import annotations

import asyncio
import dataclasses
import itertools
import json
from typing import Any

import pytest

from apollo_plugin.chat import event_broadcaster
from apollo_plugin.phone import domain, rpc_adapter, service
from apollo_plugin.rpc import domain as rpc_domain
from apollo_plugin.rpc import jsonrpc_adapter
from apollo_plugin.screen import domain as screen_domain
from apollo_plugin.screen import rpc_adapter as screen_rpc
from apollo_plugin.shared import session_requests

_SHOWING_TRIP = rpc_domain.SessionVisibility(screen_conversation_id="trip")
_CONTROLLING_TRIP = dataclasses.replace(_SHOWING_TRIP, can_control_phone=True)
_GO_BACK = domain.PressKey(domain.PhoneKey.BACK)
_OPEN_MAPS = domain.OpenApp("Karten 🗺")


class _PhoneChannel:
    def __init__(self) -> None:
        self.received: asyncio.Queue[dict[str, object]] = asyncio.Queue()

    async def send_message(self, payload: bytes) -> None:
        self.received.put_nowait(json.loads(payload))

    async def recv_message(self) -> bytes | None:
        return None

    async def close(self) -> None:
        pass


@dataclasses.dataclass(frozen=True)
class _Phone:
    channel: _PhoneChannel
    session: jsonrpc_adapter.JsonRpcNoiseSession

    async def report(self, **params: object) -> bool:
        return await self._answer("report_phone_action", params)

    async def share(self, **params: object) -> bool:
        return await self._answer("share_screen", params)

    async def next_request(self) -> str:
        async with asyncio.timeout(5):
            event: dict[str, Any] = await self.channel.received.get()
        return str(event["params"]["request_id"])

    async def _answer(self, method: str, params: dict[str, object]) -> bool:
        call = {"jsonrpc": "2.0", "id": 1, "method": method}
        reply = await self.session.handle_raw_message(
            json.dumps({**call, "params": params}).encode()
        )
        assert reply is not None
        parsed: dict[str, Any] = json.loads(reply)
        return bool(parsed["result"]["accepted"])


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
        self.hub.set_screen_observer(self.screens)
        self.phone = service.PhoneControlService(
            sender=rpc_adapter.HubActionSender(self.hub),
            queue=queue,
            next_id=lambda: f"action-{next(action_ids)}",
            timeout_seconds=timeout_seconds,
        )
        self.hub.set_control_observer(self.phone)

    async def act(self, action: domain.Action) -> domain.Report:
        return await self.phone.act("trip", action, session_requests.SendPermit())

    async def connect(self, visibility: rpc_domain.SessionVisibility) -> _Phone:
        channel = _PhoneChannel()
        session = jsonrpc_adapter.JsonRpcNoiseSession(
            channel,
            rpc_domain.CoreRpcService(
                plugin_version="0.1.0",
                handlers=rpc_domain.RpcHandlers(
                    report_phone_action_handler=rpc_adapter.PhoneRpcAdapter(self.phone),
                    share_screen_handler=screen_rpc.ScreenRpcAdapter(self.screens),
                ),
            ),
        )
        await self.hub.register(session)
        await self.hub.set_visibility(session, visibility)
        return _Phone(channel, session)


def _failed(error: domain.PhoneError) -> domain.Report:
    return domain.Report(error=error)


class TestActionRouting:
    def test_should_send_the_action_only_to_the_phone_that_offers_control(self) -> None:
        async def scenario() -> None:
            gateway = _Gateway()
            phone = await gateway.connect(_CONTROLLING_TRIP)
            screen_only = await gateway.connect(_SHOWING_TRIP)
            other_chat = await gateway.connect(
                rpc_domain.SessionVisibility(
                    screen_conversation_id="work", can_control_phone=True
                )
            )

            action = asyncio.create_task(gateway.act(_OPEN_MAPS))

            assert await phone.channel.received.get() == {
                "jsonrpc": "2.0",
                "method": "phone_action",
                "params": {
                    "request_id": "action-1",
                    "conversation_id": "trip",
                    "action": {"kind": "open_app", "app": "Karten 🗺"},
                },
            }
            assert await phone.report(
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

        asyncio.run(scenario())

    @pytest.mark.parametrize(
        "visibility",
        [
            pytest.param(_SHOWING_TRIP, id="screen without control"),
            pytest.param(
                rpc_domain.SessionVisibility("trip", can_control_phone=True),
                id="chat open in the app",
            ),
        ],
    )
    def test_should_be_unavailable_when_no_phone_offers_control_of_the_chat(
        self, visibility: rpc_domain.SessionVisibility
    ) -> None:
        async def scenario() -> None:
            gateway = _Gateway()
            phone = await gateway.connect(visibility)

            report = await gateway.act(_GO_BACK)

            assert report == _failed(domain.PhoneError.UNAVAILABLE)
            assert phone.channel.received.empty()

        asyncio.run(scenario())


class TestActionReports:
    def test_should_match_each_answer_to_its_own_action(self) -> None:
        async def scenario() -> None:
            gateway = _Gateway()
            phone = await gateway.connect(_CONTROLLING_TRIP)

            first = asyncio.create_task(gateway.act(_OPEN_MAPS))
            await phone.channel.received.get()
            await phone.report(request_id="action-1", app="Maps")
            first_report = await first
            second = asyncio.create_task(gateway.act(_GO_BACK))
            await phone.channel.received.get()
            await phone.report(request_id="action-2", app="Mail", error="stale")

            assert [first_report, await second] == [
                domain.Report(app="Maps"),
                domain.Report(app="Mail", error=domain.PhoneError.STALE),
            ]

        asyncio.run(scenario())

    def test_should_ignore_an_answer_from_a_phone_that_was_not_asked(self) -> None:
        async def scenario() -> None:
            gateway = _Gateway()
            other = await gateway.connect(_CONTROLLING_TRIP)
            asked = await gateway.connect(_CONTROLLING_TRIP)
            action = asyncio.create_task(gateway.act(_GO_BACK))
            await asked.channel.received.get()

            accepted = [
                await other.report(request_id="action-1", app="Other"),
                await asked.report(request_id="action-1", app="Asked"),
            ]

            assert accepted == [False, True]
            assert await action == domain.Report(app="Asked")

        asyncio.run(scenario())

    def test_should_accept_one_answer_per_action(self) -> None:
        async def scenario() -> None:
            gateway = _Gateway()
            phone = await gateway.connect(_CONTROLLING_TRIP)
            action = asyncio.create_task(gateway.act(_GO_BACK))
            await phone.channel.received.get()

            unknown = await phone.report(request_id="action-9")
            first = await phone.report(request_id="action-1", error="declined")
            repeated = await phone.report(request_id="action-1")
            report = await action
            finished = await phone.report(request_id="action-1")

            assert [unknown, first, repeated, finished] == [False, True, False, False]
            assert report == _failed(domain.PhoneError.DECLINED)

        asyncio.run(scenario())

    def test_should_time_out_and_refuse_a_late_answer(self) -> None:
        async def scenario() -> None:
            gateway = _Gateway(timeout_seconds=0.01)
            phone = await gateway.connect(_CONTROLLING_TRIP)

            report = await gateway.act(_GO_BACK)

            assert report == _failed(domain.PhoneError.TIMED_OUT)
            assert not await phone.report(request_id="action-1")

        asyncio.run(scenario())


class TestWaitingTurns:
    def test_should_send_looks_and_actions_one_after_the_other(self) -> None:
        async def scenario() -> None:
            gateway = _Gateway()
            phone = await gateway.connect(_CONTROLLING_TRIP)
            first = asyncio.create_task(gateway.act(_OPEN_MAPS))
            look = asyncio.create_task(gateway.screens.look("trip", picture=False))
            last = asyncio.create_task(gateway.act(_GO_BACK))

            assert await phone.next_request() == "action-1"
            await asyncio.sleep(0.01)
            assert phone.channel.received.empty()
            await phone.report(request_id="action-1", app="Maps")
            assert await phone.next_request() == "look-1"
            await asyncio.sleep(0.01)
            assert phone.channel.received.empty()
            await phone.share(request_id="look-1", app="Maps", elements="[1] map")
            assert await phone.next_request() == "action-2"
            await phone.report(request_id="action-2", app="Mail")

            assert (await first, await look, await last) == (
                domain.Report(app="Maps"),
                screen_domain.ElementList("Maps", "[1] map"),
                domain.Report(app="Mail"),
            )

        asyncio.run(scenario())

    def test_should_start_each_timeout_when_its_request_is_sent(self) -> None:
        async def scenario() -> None:
            gateway = _Gateway(timeout_seconds=0.4)
            phone = await gateway.connect(_CONTROLLING_TRIP)
            unanswered = asyncio.create_task(gateway.act(_OPEN_MAPS))
            look = asyncio.create_task(gateway.screens.look("trip"))
            action = asyncio.create_task(gateway.act(_GO_BACK))

            assert await unanswered == _failed(domain.PhoneError.TIMED_OUT)
            assert await phone.next_request() == "action-1"
            assert await phone.next_request() == "look-1"
            await phone.share(request_id="look-1", error="blocked")
            assert await phone.next_request() == "action-2"
            await phone.report(request_id="action-2", app="Mail")

            assert await look == screen_domain.Failure(
                screen_domain.FailureReason.BLOCKED
            )
            assert await action == domain.Report(app="Mail")

        asyncio.run(scenario())

    @pytest.mark.parametrize("error", ["closed", "stopped", "declined"])
    def test_should_still_send_the_next_action_after_the_user_ended_one(
        self, error: str
    ) -> None:
        async def scenario() -> None:
            gateway = _Gateway()
            phone = await gateway.connect(_CONTROLLING_TRIP)
            ended = asyncio.create_task(gateway.act(_OPEN_MAPS))
            following = asyncio.create_task(gateway.act(_GO_BACK))

            await phone.next_request()
            await phone.report(request_id="action-1", error=error)
            assert await phone.next_request() == "action-2"
            await phone.report(request_id="action-2", app="Mail")

            assert await ended == _failed(domain.PhoneError(error))
            assert await following == domain.Report(app="Mail")

        asyncio.run(scenario())

    def test_should_not_block_waiting_requests_when_the_phone_disconnects(self) -> None:
        async def scenario() -> None:
            gateway = _Gateway()
            phone = await gateway.connect(_CONTROLLING_TRIP)
            sent = asyncio.create_task(gateway.act(_OPEN_MAPS))
            action = asyncio.create_task(gateway.act(_GO_BACK))
            look = asyncio.create_task(gateway.screens.look("trip"))
            await phone.next_request()

            gateway.hub.unregister(phone.session)

            async with asyncio.timeout(1):
                assert await sent == _failed(domain.PhoneError.DISCONNECTED)
                assert await action == _failed(domain.PhoneError.UNAVAILABLE)
                assert await look == screen_domain.Failure(
                    screen_domain.FailureReason.UNAVAILABLE
                )

        asyncio.run(scenario())

    def test_should_not_hold_up_another_phone_with_another_chat(self) -> None:
        async def scenario() -> None:
            gateway = _Gateway()
            await gateway.connect(_CONTROLLING_TRIP)
            other = await gateway.connect(
                rpc_domain.SessionVisibility(screen_conversation_id="work")
            )
            unanswered = asyncio.create_task(gateway.act(_GO_BACK))
            look = asyncio.create_task(gateway.screens.look("work"))

            assert await other.next_request() == "look-1"
            await other.share(request_id="look-1", error="blocked")

            assert await look == screen_domain.Failure(
                screen_domain.FailureReason.BLOCKED
            )
            assert not unanswered.done()
            unanswered.cancel()

        asyncio.run(scenario())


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
    def test_should_not_know_the_outcome_when_control_ends_without_an_answer(
        self, visibility: rpc_domain.SessionVisibility
    ) -> None:
        async def scenario() -> None:
            gateway = _Gateway()
            phone = await gateway.connect(_CONTROLLING_TRIP)
            action = asyncio.create_task(gateway.act(_GO_BACK))
            await phone.channel.received.get()

            await gateway.hub.set_visibility(phone.session, visibility)

            assert not await phone.report(request_id="action-1")
            assert await action == _failed(domain.PhoneError.INTERRUPTED)

        asyncio.run(scenario())

    def test_should_keep_an_answer_sent_just_before_control_is_withdrawn(self) -> None:
        async def scenario() -> None:
            gateway = _Gateway()
            phone = await gateway.connect(_CONTROLLING_TRIP)
            action = asyncio.create_task(gateway.act(_GO_BACK))
            await phone.channel.received.get()

            await phone.report(request_id="action-1", app="Maps", error="closed")
            await gateway.hub.set_visibility(
                phone.session, rpc_domain.SessionVisibility()
            )
            gateway.hub.unregister(phone.session)

            assert await action == domain.Report(
                app="Maps", error=domain.PhoneError.CLOSED
            )

        asyncio.run(scenario())

    def test_should_keep_waiting_while_the_phone_still_offers_control(self) -> None:
        async def scenario() -> None:
            gateway = _Gateway()
            phone = await gateway.connect(_CONTROLLING_TRIP)
            action = asyncio.create_task(gateway.act(_GO_BACK))
            await phone.channel.received.get()

            await gateway.hub.set_visibility(
                phone.session,
                dataclasses.replace(_CONTROLLING_TRIP, previews=frozenset({"work"})),
            )

            assert await phone.report(request_id="action-1", app="Maps")
            assert await action == domain.Report(app="Maps")

        asyncio.run(scenario())

    def test_should_end_as_disconnected_only_when_the_asked_phone_disconnects(
        self,
    ) -> None:
        async def scenario() -> None:
            gateway = _Gateway()
            bystander = await gateway.connect(_CONTROLLING_TRIP)
            phone = await gateway.connect(_CONTROLLING_TRIP)
            action = asyncio.create_task(gateway.act(_GO_BACK))
            await phone.channel.received.get()

            gateway.hub.unregister(bystander.session)
            await asyncio.sleep(0)
            assert not action.done()
            gateway.hub.unregister(phone.session)

            assert await action == _failed(domain.PhoneError.DISCONNECTED)

        asyncio.run(scenario())
