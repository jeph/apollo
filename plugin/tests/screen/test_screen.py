from __future__ import annotations

import asyncio
import base64
import dataclasses
import itertools
import json
from typing import TYPE_CHECKING, Any

import pytest

from apollo_plugin.chat import attachment_store, event_broadcaster
from apollo_plugin.rpc import domain as rpc_domain
from apollo_plugin.rpc import jsonrpc_adapter
from apollo_plugin.screen import domain, rpc_adapter
from apollo_plugin.shared import session_requests
from apollo_plugin.storage import sqlalchemy_db

if TYPE_CHECKING:
    import pathlib
    from collections.abc import Iterator

    import sqlalchemy

_JPEG = b"\xff\xd8\xff\xe0picture"
_SHOWING_TRIP = rpc_domain.SessionVisibility(screen_conversation_id="trip")
_TRIP_REQUEST = {
    "jsonrpc": "2.0",
    "method": "screen_request",
    "params": {"request_id": "look-1", "conversation_id": "trip"},
}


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

    async def share(self, **params: object) -> dict[str, Any]:
        reply = await self.session.handle_raw_message(
            json.dumps(
                {"jsonrpc": "2.0", "id": 1, "method": "share_screen", "params": params}
            ).encode()
        )
        assert reply is not None
        parsed: dict[str, Any] = json.loads(reply)
        return parsed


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
        self.hub.set_screen_observer(self.screens)

    async def connect(self, visibility: rpc_domain.SessionVisibility) -> _Phone:
        channel = _PhoneChannel()
        session = jsonrpc_adapter.JsonRpcNoiseSession(
            channel,
            rpc_domain.CoreRpcService(
                plugin_version="0.1.0",
                handlers=rpc_domain.RpcHandlers(
                    share_screen_handler=rpc_adapter.ScreenRpcAdapter(self.screens)
                ),
            ),
        )
        await self.hub.register(session)
        await self.hub.set_visibility(session, visibility)
        return _Phone(channel, session)


@pytest.fixture
def engine(tmp_path: pathlib.Path) -> Iterator[sqlalchemy.Engine]:
    engine = sqlalchemy_db.create_sqlite_engine(tmp_path / "apollo.db")
    try:
        sqlalchemy_db.initialize_schema(engine)
        yield engine
    finally:
        engine.dispose()


def _image(data: bytes) -> str:
    return base64.b64encode(data).decode()


def _accepted(*, value: bool) -> dict[str, object]:
    return {"jsonrpc": "2.0", "result": {"accepted": value}, "id": 1}


class TestScreenRequestRouting:
    def test_should_only_ask_the_session_showing_that_conversation(
        self, engine: sqlalchemy.Engine
    ) -> None:
        async def scenario() -> None:
            gateway = _Gateway(engine)
            phone = await gateway.connect(_SHOWING_TRIP)
            other_chat = await gateway.connect(
                rpc_domain.SessionVisibility(screen_conversation_id="work")
            )
            screen_off = await gateway.connect(rpc_domain.SessionVisibility("trip"))

            look = asyncio.create_task(gateway.screens.look("trip"))

            assert await phone.channel.received.get() == _TRIP_REQUEST
            await phone.share(
                request_id="look-1", app="Maps", image_base64=_image(_JPEG)
            )
            assert await look == domain.Picture("Maps", "picture", _JPEG)
            assert other_chat.channel.received.empty()
            assert screen_off.channel.received.empty()

        asyncio.run(scenario())

    def test_should_ask_only_the_most_recent_of_two_eligible_sessions(
        self, engine: sqlalchemy.Engine
    ) -> None:
        async def scenario() -> None:
            gateway = _Gateway(engine)
            earlier = await gateway.connect(_SHOWING_TRIP)
            latest = await gateway.connect(_SHOWING_TRIP)

            look = asyncio.create_task(gateway.screens.look("trip"))

            assert await latest.channel.received.get() == _TRIP_REQUEST
            assert earlier.channel.received.empty()
            await latest.share(request_id="look-1", error="denied")
            assert await look == domain.Failure(domain.FailureReason.DENIED)

        asyncio.run(scenario())

    def test_should_be_unavailable_when_no_session_can_show_the_conversation(
        self, engine: sqlalchemy.Engine
    ) -> None:
        async def scenario() -> None:
            gateway = _Gateway(engine)
            phone = await gateway.connect(rpc_domain.SessionVisibility("trip"))

            look = await gateway.screens.look("trip")

            assert look == domain.Failure(domain.FailureReason.UNAVAILABLE)
            assert phone.channel.received.empty()

        asyncio.run(scenario())


class TestScreenRequestContents:
    @pytest.mark.parametrize(
        ("picture", "can_control_phone", "extra"),
        [
            pytest.param(True, True, {"elements": True}, id="both"),
            pytest.param(
                False, True, {"picture": False, "elements": True}, id="elements only"
            ),
            pytest.param(False, False, {}, id="a picture when nothing else is offered"),
        ],
    )
    def test_should_ask_for_elements_only_while_the_phone_offers_control(
        self,
        engine: sqlalchemy.Engine,
        *,
        picture: bool,
        can_control_phone: bool,
        extra: dict[str, bool],
    ) -> None:
        async def scenario() -> None:
            gateway = _Gateway(engine)
            phone = await gateway.connect(
                dataclasses.replace(_SHOWING_TRIP, can_control_phone=can_control_phone)
            )
            look = asyncio.create_task(gateway.screens.look("trip", picture=picture))

            asked = await phone.channel.received.get()
            await phone.share(request_id="look-1", error="failed")
            await look

            assert asked["params"] == {
                "request_id": "look-1",
                "conversation_id": "trip",
                **extra,
            }

        asyncio.run(scenario())

    def test_should_look_at_the_phone_that_can_also_be_controlled(
        self, engine: sqlalchemy.Engine
    ) -> None:
        async def scenario() -> None:
            gateway = _Gateway(engine)
            controllable = await gateway.connect(
                dataclasses.replace(_SHOWING_TRIP, can_control_phone=True)
            )
            screen_only = await gateway.connect(_SHOWING_TRIP)

            look = asyncio.create_task(gateway.screens.look("trip"))
            await controllable.channel.received.get()
            await controllable.share(request_id="look-1", error="failed")
            await look

            assert screen_only.channel.received.empty()

        asyncio.run(scenario())


class TestScreenAnswers:
    @pytest.mark.parametrize(
        ("params", "expected"),
        [
            pytest.param(
                {"image_base64": _image(_JPEG), "elements": '[1] button "重庆"'},
                domain.Picture(
                    "Maps",
                    "picture",
                    _JPEG,
                    '[1] button "重庆"',
                    can_control_phone=True,
                ),
                id="picture and elements",
            ),
            pytest.param(
                {"image_base64": _image(_JPEG)},
                domain.Picture("Maps", "picture", _JPEG, can_control_phone=True),
                id="picture without elements",
            ),
            pytest.param(
                {"elements": '[1] button "重庆"'},
                domain.ElementList("Maps", '[1] button "重庆"'),
                id="elements only",
            ),
        ],
    )
    def test_should_return_what_a_controllable_phone_shared(
        self,
        engine: sqlalchemy.Engine,
        params: dict[str, object],
        expected: domain.Look,
    ) -> None:
        async def scenario() -> None:
            gateway = _Gateway(engine)
            phone = await gateway.connect(
                dataclasses.replace(_SHOWING_TRIP, can_control_phone=True)
            )
            look = asyncio.create_task(gateway.screens.look("trip"))
            await phone.channel.received.get()

            await phone.share(request_id="look-1", app="Maps", **params)

            assert await look == expected

        asyncio.run(scenario())

    @pytest.mark.parametrize("reason", ["closed", "denied", "blocked", "failed"])
    def test_should_report_why_the_phone_could_not_take_a_picture(
        self, engine: sqlalchemy.Engine, reason: str
    ) -> None:
        async def scenario() -> None:
            gateway = _Gateway(engine)
            phone = await gateway.connect(_SHOWING_TRIP)
            look = asyncio.create_task(gateway.screens.look("trip"))
            await phone.channel.received.get()

            reply = await phone.share(request_id="look-1", error=reason)

            assert reply == _accepted(value=True)
            assert await look == domain.Failure(domain.FailureReason(reason))

        asyncio.run(scenario())

    def test_should_ignore_an_answer_from_a_session_that_was_not_asked(
        self, engine: sqlalchemy.Engine
    ) -> None:
        async def scenario() -> None:
            gateway = _Gateway(engine)
            other = await gateway.connect(_SHOWING_TRIP)
            asked = await gateway.connect(_SHOWING_TRIP)
            look = asyncio.create_task(gateway.screens.look("trip"))
            await asked.channel.received.get()

            wrong = await other.share(request_id="look-1", error="closed")
            right = await asked.share(request_id="look-1", image_base64=_image(_JPEG))

            assert (wrong, right) == (_accepted(value=False), _accepted(value=True))
            assert await look == domain.Picture(None, "picture", _JPEG)

        asyncio.run(scenario())

    def test_should_not_accept_an_unknown_or_already_answered_request(
        self, engine: sqlalchemy.Engine
    ) -> None:
        async def scenario() -> None:
            gateway = _Gateway(engine)
            phone = await gateway.connect(_SHOWING_TRIP)
            look = asyncio.create_task(gateway.screens.look("trip"))
            await phone.channel.received.get()

            unknown = await phone.share(request_id="look-9", error="failed")
            first = await phone.share(request_id="look-1", error="blocked")
            repeated = await phone.share(request_id="look-1", error="failed")
            await look
            finished = await phone.share(request_id="look-1", error="failed")

            assert [unknown, first, repeated, finished] == [
                _accepted(value=False),
                _accepted(value=True),
                _accepted(value=False),
                _accepted(value=False),
            ]
            assert look.result() == domain.Failure(domain.FailureReason.BLOCKED)

        asyncio.run(scenario())

    @pytest.mark.parametrize(
        "params",
        [
            {},
            {"image_base64": _image(_JPEG), "error": "failed"},
            {"error": "timed_out"},
            {"image_base64": "????"},
            {"image_base64": _image(b"\x89PNG\r\n\x1a\n")},
            {"image_base64": _image(_JPEG.ljust(domain.MAX_JPEG_BYTES + 1, b"x"))},
            {"image_base64": _image(_JPEG.ljust(domain.MAX_JPEG_BYTES + 3, b"x"))},
        ],
        ids=[
            "neither",
            "both",
            "gateway-only reason",
            "not base64",
            "png",
            "one byte over",
            "longer than the schema allows",
        ],
    )
    def test_should_reject_an_invalid_answer_and_keep_waiting_for_a_valid_one(
        self, engine: sqlalchemy.Engine, params: dict[str, object]
    ) -> None:
        async def scenario() -> None:
            gateway = _Gateway(engine)
            phone = await gateway.connect(_SHOWING_TRIP)
            look = asyncio.create_task(gateway.screens.look("trip"))
            await phone.channel.received.get()

            rejected = await phone.share(request_id="look-1", **params)
            accepted = await phone.share(request_id="look-1", error="failed")

            assert rejected["error"] in (
                _invalid("Invalid request parameters"),
                _invalid("Request failed"),
            )
            assert accepted == _accepted(value=True)
            assert await look == domain.Failure(domain.FailureReason.FAILED)

        asyncio.run(scenario())


class TestEndedLooks:
    @pytest.mark.parametrize(
        "visibility",
        [
            rpc_domain.SessionVisibility(),
            rpc_domain.SessionVisibility("trip"),
            rpc_domain.SessionVisibility(screen_conversation_id="work"),
        ],
        ids=["closed", "turned off", "switched chat"],
    )
    def test_should_end_as_closed_when_the_screen_is_withdrawn_before_answering(
        self, engine: sqlalchemy.Engine, visibility: rpc_domain.SessionVisibility
    ) -> None:
        async def scenario() -> None:
            gateway = _Gateway(engine)
            phone = await gateway.connect(_SHOWING_TRIP)
            look = asyncio.create_task(gateway.screens.look("trip"))
            await phone.channel.received.get()

            await gateway.hub.set_visibility(phone.session, visibility)
            late = await phone.share(request_id="look-1", image_base64=_image(_JPEG))

            assert late == _accepted(value=False)
            assert await look == domain.Failure(domain.FailureReason.CLOSED)

        asyncio.run(scenario())

    @pytest.mark.parametrize(
        "visibility",
        [
            dataclasses.replace(_SHOWING_TRIP, conversation_id="trip"),
            dataclasses.replace(_SHOWING_TRIP, previews=frozenset({"work"})),
            dataclasses.replace(_SHOWING_TRIP, can_control_phone=True),
        ],
        ids=["assistant opened", "previews changed", "control turned on"],
    )
    def test_should_keep_waiting_while_the_phone_still_shows_the_same_screen(
        self, engine: sqlalchemy.Engine, visibility: rpc_domain.SessionVisibility
    ) -> None:
        async def scenario() -> None:
            gateway = _Gateway(engine)
            phone = await gateway.connect(_SHOWING_TRIP)
            look = asyncio.create_task(gateway.screens.look("trip"))
            await phone.channel.received.get()

            await gateway.hub.set_visibility(phone.session, visibility)
            await phone.share(request_id="look-1", image_base64=_image(_JPEG))

            assert await look == domain.Picture(None, "picture", _JPEG)

        asyncio.run(scenario())

    def test_should_end_as_unavailable_when_the_asked_phone_disconnects(
        self, engine: sqlalchemy.Engine
    ) -> None:
        async def scenario() -> None:
            gateway = _Gateway(engine)
            bystander = await gateway.connect(_SHOWING_TRIP)
            phone = await gateway.connect(_SHOWING_TRIP)
            look = asyncio.create_task(gateway.screens.look("trip"))
            await phone.channel.received.get()

            gateway.hub.unregister(bystander.session)
            await asyncio.sleep(0)
            assert not look.done()
            gateway.hub.unregister(phone.session)

            assert await look == domain.Failure(domain.FailureReason.UNAVAILABLE)

        asyncio.run(scenario())

    def test_should_time_out_and_refuse_a_late_picture(
        self, engine: sqlalchemy.Engine
    ) -> None:
        async def scenario() -> None:
            gateway = _Gateway(engine, timeout_seconds=0.01)
            phone = await gateway.connect(_SHOWING_TRIP)

            look = await gateway.screens.look("trip")
            late = await phone.share(request_id="look-1", image_base64=_image(_JPEG))

            assert look == domain.Failure(domain.FailureReason.TIMED_OUT)
            assert late == _accepted(value=False)

        asyncio.run(scenario())

    def test_should_refuse_a_picture_after_the_look_is_cancelled(
        self, engine: sqlalchemy.Engine
    ) -> None:
        async def scenario() -> None:
            gateway = _Gateway(engine)
            phone = await gateway.connect(_SHOWING_TRIP)
            look = asyncio.create_task(gateway.screens.look("trip"))
            await phone.channel.received.get()

            look.cancel()
            with pytest.raises(asyncio.CancelledError):
                await look

            late = await phone.share(request_id="look-1", image_base64=_image(_JPEG))
            assert late == _accepted(value=False)

        asyncio.run(scenario())

    def test_should_fail_when_the_picture_cannot_be_stored(
        self, engine: sqlalchemy.Engine
    ) -> None:
        async def scenario() -> None:
            gateway = _Gateway(engine)
            phone = await gateway.connect(_SHOWING_TRIP)
            look = asyncio.create_task(gateway.screens.look("trip"))
            await phone.channel.received.get()
            attachment_store.AttachmentRow.metadata.drop_all(engine)

            await phone.share(request_id="look-1", image_base64=_image(_JPEG))

            assert await look == domain.Failure(domain.FailureReason.FAILED)

        asyncio.run(scenario())


def _invalid(details: str) -> dict[str, object]:
    return {
        "code": jsonrpc_adapter.JSONRPC_INVALID_PARAMS_CODE,
        "message": "Invalid params",
        "data": {
            "reason": "invalid_params",
            "details": details,
            "min_protocol_version": None,
            "max_protocol_version": None,
        },
    }
