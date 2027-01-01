from __future__ import annotations

import asyncio
import dataclasses
import itertools
from typing import TYPE_CHECKING, Any

import pytest

from apollo_plugin.chat import attachment_store, event_broadcaster
from apollo_plugin.rpc import domain as rpc_domain
from apollo_plugin.rpc import jsonrpc_adapter, message_codec
from apollo_plugin.screen import domain, rpc_adapter
from apollo_plugin.shared import session_requests

if TYPE_CHECKING:
    import sqlalchemy

_JPEG = b"\xff\xd8\xff\xe0picture"
_SHOWING_TRIP = rpc_domain.SessionVisibility(screen_conversation_id="trip")
_TRIP_REQUEST = {
    "jsonrpc": "2.0",
    "method": "screen_request",
    "params": {"request_id": "look-1", "conversation_id": "trip"},
}
_ACKNOWLEDGED = {"jsonrpc": "2.0", "result": {}, "id": 1}


class _DeviceChannel:
    def __init__(self) -> None:
        self.received: asyncio.Queue[dict[str, object]] = asyncio.Queue()

    async def send_message(self, payload: bytes) -> None:
        self.received.put_nowait(message_codec.decode(payload))

    async def recv_message(self) -> bytes | None:
        return None

    async def close(self) -> None:
        pass


@dataclasses.dataclass(frozen=True)
class _Device:
    channel: _DeviceChannel
    session: jsonrpc_adapter.JsonRpcNoiseSession

    async def share(self, **params: object) -> dict[str, Any]:
        reply = await self.session.handle_raw_message(
            message_codec.encode(
                {"jsonrpc": "2.0", "id": 1, "method": "share_screen", "params": params}
            )
        )
        assert reply is not None
        return message_codec.decode(reply)


class _Gateway:
    def __init__(self, engine: sqlalchemy.Engine, timeout_seconds: float = 5) -> None:
        self.hub = event_broadcaster.SessionEventHub()
        look_ids = itertools.count(1)
        self.screens = domain.ScreenService(
            requester=rpc_adapter.HubScreenRequester(self.hub),
            queue=session_requests.RequestQueue(),
            attachments=attachment_store.SqlAlchemyAttachmentStore(
                engine, id_factory=lambda: "picture"
            ),
            next_id=lambda: f"look-{next(look_ids)}",
            timeout_seconds=timeout_seconds,
        )
        self.hub.add_observer(self.screens, lambda shown: shown.screen_conversation_id)

    async def connect(self, visibility: rpc_domain.SessionVisibility) -> _Device:
        channel = _DeviceChannel()
        session = jsonrpc_adapter.JsonRpcNoiseSession(
            channel,
            rpc_domain.RpcHandlers(
                share_screen=rpc_adapter.ScreenRpcAdapter(
                    self.screens
                ).handle_share_screen
            ),
        )
        await self.hub.register(session)
        await self.hub.set_visibility(session, visibility)
        return _Device(channel, session)


class TestScreenRequestRouting:
    async def test_should_only_ask_the_session_showing_that_conversation(
        self, engine: sqlalchemy.Engine
    ) -> None:
        gateway = _Gateway(engine)
        device = await gateway.connect(_SHOWING_TRIP)
        other_chat = await gateway.connect(
            rpc_domain.SessionVisibility(screen_conversation_id="work")
        )
        screen_off = await gateway.connect(
            rpc_domain.SessionVisibility(frozenset({"trip"}))
        )

        look = asyncio.create_task(gateway.screens.look("trip"))

        assert await device.channel.received.get() == _TRIP_REQUEST
        await device.share(request_id="look-1", app="Maps", data=_JPEG)
        assert await look == domain.Picture("Maps", "picture", _JPEG)
        assert other_chat.channel.received.empty()
        assert screen_off.channel.received.empty()

    async def test_should_ask_only_the_most_recent_of_two_eligible_sessions(
        self, engine: sqlalchemy.Engine
    ) -> None:
        gateway = _Gateway(engine)
        earlier = await gateway.connect(_SHOWING_TRIP)
        latest = await gateway.connect(_SHOWING_TRIP)

        look = asyncio.create_task(gateway.screens.look("trip"))

        assert await latest.channel.received.get() == _TRIP_REQUEST
        assert earlier.channel.received.empty()
        await latest.share(request_id="look-1", error="denied")
        assert await look == domain.Failure(domain.FailureReason.DENIED)

    async def test_should_be_unavailable_when_no_session_can_show_the_conversation(
        self, engine: sqlalchemy.Engine
    ) -> None:
        gateway = _Gateway(engine)
        device = await gateway.connect(
            rpc_domain.SessionVisibility(frozenset({"trip"}))
        )

        look = await gateway.screens.look("trip")

        assert look == domain.Failure(domain.FailureReason.UNAVAILABLE)
        assert device.channel.received.empty()


class TestScreenRequestContents:
    @pytest.mark.parametrize(
        ("picture", "can_control_android", "extra"),
        [
            pytest.param(True, True, {}, id="both"),
            pytest.param(False, True, {"picture": False}, id="elements only"),
            pytest.param(False, False, {}, id="a picture when nothing else is offered"),
        ],
    )
    async def test_should_only_skip_the_picture_while_the_device_offers_control(
        self,
        engine: sqlalchemy.Engine,
        *,
        picture: bool,
        can_control_android: bool,
        extra: dict[str, bool],
    ) -> None:
        gateway = _Gateway(engine)
        device = await gateway.connect(
            dataclasses.replace(_SHOWING_TRIP, can_control_android=can_control_android)
        )
        look = asyncio.create_task(gateway.screens.look("trip", picture=picture))

        asked = await device.channel.received.get()
        await device.share(request_id="look-1", error="failed")
        await look

        assert asked["params"] == {
            "request_id": "look-1",
            "conversation_id": "trip",
            **extra,
        }

    async def test_should_look_at_the_device_that_can_also_be_controlled(
        self, engine: sqlalchemy.Engine
    ) -> None:
        gateway = _Gateway(engine)
        controllable = await gateway.connect(
            dataclasses.replace(_SHOWING_TRIP, can_control_android=True)
        )
        screen_only = await gateway.connect(_SHOWING_TRIP)

        look = asyncio.create_task(gateway.screens.look("trip"))
        await controllable.channel.received.get()
        await controllable.share(request_id="look-1", error="failed")
        await look

        assert screen_only.channel.received.empty()


class TestScreenAnswers:
    @pytest.mark.parametrize(
        ("params", "expected"),
        [
            pytest.param(
                {"data": _JPEG, "elements": '[1] button "重庆"'},
                domain.Picture(
                    "Maps",
                    "picture",
                    _JPEG,
                    '[1] button "重庆"',
                    can_control_android=True,
                ),
                id="picture and elements",
            ),
            pytest.param(
                {"data": _JPEG},
                domain.Picture("Maps", "picture", _JPEG, can_control_android=True),
                id="picture without elements",
            ),
            pytest.param(
                {"elements": '[1] button "重庆"'},
                domain.ElementList("Maps", '[1] button "重庆"'),
                id="elements only",
            ),
        ],
    )
    async def test_should_return_what_a_controllable_device_shared(
        self,
        engine: sqlalchemy.Engine,
        params: dict[str, object],
        expected: domain.Look,
    ) -> None:
        gateway = _Gateway(engine)
        device = await gateway.connect(
            dataclasses.replace(_SHOWING_TRIP, can_control_android=True)
        )
        look = asyncio.create_task(gateway.screens.look("trip"))
        await device.channel.received.get()

        await device.share(request_id="look-1", app="Maps", **params)

        assert await look == expected

    @pytest.mark.parametrize("reason", ["closed", "denied", "blocked", "failed"])
    async def test_should_report_why_the_device_could_not_take_a_picture(
        self, engine: sqlalchemy.Engine, reason: str
    ) -> None:
        gateway = _Gateway(engine)
        device = await gateway.connect(_SHOWING_TRIP)
        look = asyncio.create_task(gateway.screens.look("trip"))
        await device.channel.received.get()

        reply = await device.share(request_id="look-1", error=reason)

        assert reply == _ACKNOWLEDGED
        assert await look == domain.Failure(domain.FailureReason(reason))

    async def test_should_ignore_an_answer_from_a_session_that_was_not_asked(
        self, engine: sqlalchemy.Engine
    ) -> None:
        gateway = _Gateway(engine)
        other = await gateway.connect(_SHOWING_TRIP)
        asked = await gateway.connect(_SHOWING_TRIP)
        look = asyncio.create_task(gateway.screens.look("trip"))
        await asked.channel.received.get()

        ignored = await other.share(request_id="look-1", error="closed")
        await asked.share(request_id="look-1", data=_JPEG)

        assert ignored == _ACKNOWLEDGED
        assert await look == domain.Picture(None, "picture", _JPEG)

    async def test_should_ignore_an_answer_to_an_unknown_or_already_answered_request(
        self, engine: sqlalchemy.Engine
    ) -> None:
        gateway = _Gateway(engine)
        device = await gateway.connect(_SHOWING_TRIP)
        look = asyncio.create_task(gateway.screens.look("trip"))
        await device.channel.received.get()

        unknown = await device.share(request_id="look-9", error="failed")
        first = await device.share(request_id="look-1", error="blocked")
        repeated = await device.share(request_id="look-1", error="failed")
        await look
        finished = await device.share(request_id="look-1", error="failed")

        assert [unknown, first, repeated, finished] == [_ACKNOWLEDGED] * 4
        assert look.result() == domain.Failure(domain.FailureReason.BLOCKED)

    @pytest.mark.parametrize(
        "params",
        [
            {},
            {"app": "Maps"},
            {"error": "failed", "data": _JPEG},
            {"error": "failed", "elements": "[1] button"},
            {"error": "failed", "data": _JPEG, "elements": "[1] button"},
            {"error": "timed_out"},
            {"data": "/9j/AAE="},
            {"data": b"\x89PNG\r\n\x1a\n"},
            {"data": _JPEG.ljust(domain.MAX_JPEG_BYTES + 1, b"x")},
        ],
        ids=[
            "nothing",
            "only an app",
            "error with a picture",
            "error with elements",
            "everything",
            "gateway-only reason",
            "picture as text",
            "png",
            "one byte over",
        ],
    )
    async def test_should_reject_an_invalid_answer_and_keep_waiting_for_a_valid_one(
        self, engine: sqlalchemy.Engine, params: dict[str, object]
    ) -> None:
        gateway = _Gateway(engine)
        device = await gateway.connect(_SHOWING_TRIP)
        look = asyncio.create_task(gateway.screens.look("trip"))
        await device.channel.received.get()

        rejected = await device.share(request_id="look-1", **params)
        accepted = await device.share(request_id="look-1", error="failed")

        assert rejected["error"] in (
            _invalid("Invalid request parameters"),
            _invalid("Request failed"),
        )
        assert accepted == _ACKNOWLEDGED
        assert await look == domain.Failure(domain.FailureReason.FAILED)


class TestEndedLooks:
    @pytest.mark.parametrize(
        "visibility",
        [
            rpc_domain.SessionVisibility(),
            rpc_domain.SessionVisibility(frozenset({"trip"})),
            rpc_domain.SessionVisibility(screen_conversation_id="work"),
        ],
        ids=["closed", "turned off", "switched chat"],
    )
    async def test_should_end_as_closed_when_the_screen_is_withdrawn_before_answering(
        self, engine: sqlalchemy.Engine, visibility: rpc_domain.SessionVisibility
    ) -> None:
        gateway = _Gateway(engine)
        device = await gateway.connect(_SHOWING_TRIP)
        look = asyncio.create_task(gateway.screens.look("trip"))
        await device.channel.received.get()

        await gateway.hub.set_visibility(device.session, visibility)
        late = await device.share(request_id="look-1", data=_JPEG)

        assert late == _ACKNOWLEDGED
        assert await look == domain.Failure(domain.FailureReason.CLOSED)

    @pytest.mark.parametrize(
        "visibility",
        [
            dataclasses.replace(_SHOWING_TRIP, conversation_ids=frozenset({"trip"})),
            dataclasses.replace(_SHOWING_TRIP, previews=frozenset({"work"})),
            dataclasses.replace(_SHOWING_TRIP, can_control_android=True),
        ],
        ids=["assistant opened", "previews changed", "control turned on"],
    )
    async def test_should_keep_waiting_while_the_device_still_shows_the_same_screen(
        self, engine: sqlalchemy.Engine, visibility: rpc_domain.SessionVisibility
    ) -> None:
        gateway = _Gateway(engine)
        device = await gateway.connect(_SHOWING_TRIP)
        look = asyncio.create_task(gateway.screens.look("trip"))
        await device.channel.received.get()

        await gateway.hub.set_visibility(device.session, visibility)
        await device.share(request_id="look-1", data=_JPEG)

        assert await look == domain.Picture(None, "picture", _JPEG)

    async def test_should_end_as_unavailable_when_the_asked_device_disconnects(
        self, engine: sqlalchemy.Engine
    ) -> None:
        gateway = _Gateway(engine)
        bystander = await gateway.connect(_SHOWING_TRIP)
        device = await gateway.connect(_SHOWING_TRIP)
        look = asyncio.create_task(gateway.screens.look("trip"))
        await device.channel.received.get()

        gateway.hub.unregister(bystander.session)
        await asyncio.sleep(0)
        assert not look.done()
        gateway.hub.unregister(device.session)

        assert await look == domain.Failure(domain.FailureReason.UNAVAILABLE)

    async def test_should_time_out_and_ignore_a_late_picture(
        self, engine: sqlalchemy.Engine
    ) -> None:
        gateway = _Gateway(engine, timeout_seconds=0.01)
        device = await gateway.connect(_SHOWING_TRIP)

        look = await gateway.screens.look("trip")
        late = await device.share(request_id="look-1", data=_JPEG)

        assert look == domain.Failure(domain.FailureReason.TIMED_OUT)
        assert late == _ACKNOWLEDGED

    async def test_should_ignore_a_picture_after_the_look_is_cancelled(
        self, engine: sqlalchemy.Engine
    ) -> None:
        gateway = _Gateway(engine)
        device = await gateway.connect(_SHOWING_TRIP)
        look = asyncio.create_task(gateway.screens.look("trip"))
        await device.channel.received.get()

        look.cancel()
        with pytest.raises(asyncio.CancelledError):
            await look

        late = await device.share(request_id="look-1", data=_JPEG)
        assert late == _ACKNOWLEDGED

    async def test_should_fail_when_the_picture_cannot_be_stored(
        self, engine: sqlalchemy.Engine
    ) -> None:
        gateway = _Gateway(engine)
        device = await gateway.connect(_SHOWING_TRIP)
        look = asyncio.create_task(gateway.screens.look("trip"))
        await device.channel.received.get()
        attachment_store.AttachmentRow.metadata.drop_all(engine)

        await device.share(request_id="look-1", data=_JPEG)

        assert await look == domain.Failure(domain.FailureReason.FAILED)


def _invalid(details: str) -> dict[str, object]:
    return {
        "code": -32602,
        "message": "Invalid params",
        "data": {
            "reason": "invalid_params",
            "details": details,
        },
    }
