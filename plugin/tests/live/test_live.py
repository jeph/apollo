from __future__ import annotations

import asyncio
from typing import Any

import pytest

from apollo_plugin.live import call_context, domain, earlier_chat, rpc_adapter
from apollo_plugin.rpc import domain as rpc_domain
from apollo_plugin.rpc import jsonrpc_adapter, message_codec
from apollo_plugin.shared import device_platform

_LARGE_OFFER = "v=0\r\n" + "a=candidate:1 1 udp 1 192.0.2.7 9 typ host\r\n" * 1000
_LARGE_ANSWER = "v=0\r\n" + "a=candidate:2 1 udp 1 192.0.2.8 9 typ host\r\n" * 1000
_RESETS_AT_MS = 1_798_000_000_000
_STATUS = domain.Status(
    is_signed_in=False, voices=("juniper", "sol"), default_voice="juniper"
)


class _Calls:
    def __init__(self, outcome: domain.Call | domain.LiveError) -> None:
        self._outcome = outcome
        self.offers: list[domain.Offer] = []

    async def start(self, offer: domain.Offer) -> domain.Call:
        self.offers.append(offer)
        if isinstance(self._outcome, domain.LiveError):
            raise self._outcome
        return self._outcome

    async def status(self) -> domain.Status:
        return _STATUS


class _Judge:
    def __init__(self, *, outcome: bool | domain.LiveError) -> None:
        self._outcome = outcome
        self.tellings: list[domain.Telling] = []

    async def was_told(self, telling: domain.Telling) -> bool:
        self.tellings.append(telling)
        if isinstance(self._outcome, domain.LiveError):
            raise self._outcome
        return self._outcome


class _ClosedChannel:
    async def send_message(self, payload: bytes) -> None:
        raise AssertionError(payload)

    async def recv_message(self) -> bytes | None:
        return None

    async def close(self) -> None:
        return None


class _Chats:
    def __init__(self, earlier: earlier_chat.EarlierChat) -> None:
        self._earlier = earlier

    async def read_latest(self, conversation_id: str) -> earlier_chat.EarlierChat:
        assert conversation_id == "trip"
        return self._earlier


_NO_CHATS = _Chats(earlier_chat.EarlierChat())


def _handlers(live: rpc_adapter.LiveRpcAdapter) -> rpc_domain.RpcHandlers:
    return rpc_domain.RpcHandlers(
        start_live=live.handle_start_live,
        start_pilot=live.handle_start_pilot,
        live_status=live.handle_live_status,
        check_telling=live.handle_check_telling,
    )


def _call(
    service: domain.LiveService,
    method: str,
    params: dict[str, object],
    chats: earlier_chat.ChatReader = _NO_CHATS,
) -> dict[str, Any]:
    live = rpc_adapter.LiveRpcAdapter(service, chats)
    session = jsonrpc_adapter.JsonRpcNoiseSession(
        _ClosedChannel(),
        _handlers(live),
    )
    request = {"jsonrpc": "2.0", "id": 1, "method": method, "params": params}
    reply = asyncio.run(session.handle_raw_message(message_codec.encode(request)))
    assert reply is not None
    return message_codec.decode(reply)


def _start(calls: domain.CallStarter | None) -> dict[str, Any]:
    return _call(
        domain.LiveService(calls),
        "start_live",
        {
            "offer_sdp": _LARGE_OFFER,
            "voice": "marin",
            "language": "pt-PT",
            "agent_name": "Jarvis",
        },
    )


class TestStartingACall:
    def test_should_return_the_answer_to_a_large_offer(self) -> None:
        calls = _Calls(domain.Call(call_id="call-1", answer_sdp=_LARGE_ANSWER))

        reply = _start(calls)

        assert reply == {
            "jsonrpc": "2.0",
            "id": 1,
            "result": {"answer_sdp": _LARGE_ANSWER},
        }
        assert calls.offers == [
            domain.Offer(
                sdp=_LARGE_OFFER,
                voice="marin",
                language="pt-PT",
                agent_name="Jarvis",
            )
        ]

    @pytest.mark.parametrize(
        ("calls", "error"),
        [
            (
                _Calls(domain.NotSignedInError()),
                {
                    "code": -32007,
                    "message": "Not signed in to ChatGPT",
                    "data": {"reason": "live_not_signed_in"},
                },
            ),
            (
                _Calls(domain.UsedUpError(resets_at_ms=_RESETS_AT_MS)),
                {
                    "code": -32008,
                    "message": "Voice allowance used up",
                    "data": {"reason": "live_used_up", "resets_at_ms": _RESETS_AT_MS},
                },
            ),
            (
                _Calls(domain.RefusedError("Unknown voice")),
                {
                    "code": -32009,
                    "message": "Call refused",
                    "data": {
                        "reason": "live_refused",
                        "provider_message": "Unknown voice",
                    },
                },
            ),
            (
                _Calls(domain.UnavailableError()),
                {
                    "code": -32010,
                    "message": "Live unavailable",
                    "data": {"reason": "live_unavailable"},
                },
            ),
            (
                None,
                {
                    "code": -32010,
                    "message": "Live unavailable",
                    "data": {"reason": "live_unavailable"},
                },
            ),
        ],
        ids=[
            "not signed in",
            "used up",
            "refused",
            "unreachable",
            "not set up",
        ],
    )
    def test_should_tell_the_device_why_no_call_started(
        self, calls: domain.CallStarter | None, error: dict[str, Any]
    ) -> None:
        expected = {
            **error,
            "data": {
                "details": "Request failed",
                **error["data"],
            },
        }

        reply = _start(calls)

        assert reply == {"jsonrpc": "2.0", "id": 1, "error": expected}

    def test_should_shorten_a_long_provider_message(self) -> None:
        reply = _start(_Calls(domain.RefusedError(f" {'é' * 5000}\n")))

        assert reply["error"]["data"]["provider_message"] == "é" * 300


_PILOT_PARAMS: dict[str, object] = {
    "offer_sdp": _LARGE_OFFER,
    "platform": "macos",
    "width": 720,
    "height": 1600,
    "language": "pt-PT",
    "time_zone": "Europe/Lisbon",
    "agent_name": "Jarvis",
}


class _Pilot:
    def __init__(self, outcome: domain.Call | domain.LiveError) -> None:
        self._outcome = outcome
        self.offers: list[domain.PilotOffer] = []

    async def start(self, offer: domain.PilotOffer) -> domain.Call:
        self.offers.append(offer)
        if isinstance(self._outcome, domain.LiveError):
            raise self._outcome
        return self._outcome


def _start_pilot(
    pilot: domain.PilotStarter | None, **changes: object
) -> dict[str, Any]:
    return _call(
        domain.LiveService(None, pilot=pilot),
        "start_pilot",
        {**_PILOT_PARAMS, **changes},
    )


_INVALID_PARAMS = {
    "code": -32602,
    "message": "Invalid params",
    "data": {"reason": "invalid_params", "details": "Invalid request parameters"},
}


class TestStartingPilot:
    def test_should_return_the_answer_to_a_large_offer(self) -> None:
        pilot = _Pilot(domain.Call(call_id="call-1", answer_sdp=_LARGE_ANSWER))

        reply = _start_pilot(pilot)

        assert reply["result"] == {"answer_sdp": _LARGE_ANSWER}
        assert pilot.offers == [
            domain.PilotOffer(
                sdp=_LARGE_OFFER,
                platform=device_platform.DevicePlatform.MACOS,
                width=720,
                height=1600,
                language="pt-PT",
                time_zone="Europe/Lisbon",
                agent_name="Jarvis",
            )
        ]

    def test_should_pass_on_the_chat_it_goes_on_in(self) -> None:
        line = earlier_chat.Line(earlier_chat.Writer.USER, "Find a train")
        earlier = earlier_chat.EarlierChat((line,), is_complete=False)
        pilot = _Pilot(domain.Call(call_id="call-1", answer_sdp="v=0"))

        _call(
            domain.LiveService(None, pilot=pilot),
            "start_pilot",
            {
                "offer_sdp": "v=0",
                "platform": "android",
                "width": 720,
                "height": 1600,
                "language": "pt-PT",
                "agent_name": "Jarvis",
                "conversation_id": "trip",
            },
            _Chats(earlier),
        )

        assert pilot.offers == [
            domain.PilotOffer(
                sdp="v=0",
                platform=device_platform.DevicePlatform.ANDROID,
                width=720,
                height=1600,
                language="pt-PT",
                agent_name="Jarvis",
                earlier=earlier,
            )
        ]

    @pytest.mark.parametrize(
        ("pilot", "reason"),
        [
            (_Pilot(domain.NotSignedInError()), "live_not_signed_in"),
            (_Pilot(domain.RefusedError("No")), "live_refused"),
            (None, "live_unavailable"),
        ],
    )
    def test_should_tell_the_device_why_pilot_did_not_start(
        self, pilot: domain.PilotStarter | None, reason: str
    ) -> None:
        reply = _start_pilot(pilot)

        assert reply["error"]["data"]["reason"] == reason

    @pytest.mark.parametrize(
        ("name", "expected"),
        [
            ("android", device_platform.DevicePlatform.ANDROID),
            ("macos", device_platform.DevicePlatform.MACOS),
            ("windows", device_platform.DevicePlatform.WINDOWS),
        ],
    )
    def test_should_know_which_platform_the_device_runs(
        self, name: str, expected: device_platform.DevicePlatform
    ) -> None:
        pilot = _Pilot(domain.Call(call_id="call-1", answer_sdp="v=0"))

        reply = _start_pilot(pilot, platform=name)

        assert reply["result"] == {"answer_sdp": "v=0"}
        (offer,) = pilot.offers
        assert offer.platform is expected

    @pytest.mark.parametrize("platform", ["linux", "macOS", "", None, 1])
    def test_should_refuse_an_unknown_platform(self, platform: object) -> None:
        pilot = _Pilot(domain.Call(call_id="call-1", answer_sdp="v=0"))

        reply = _start_pilot(pilot, platform=platform)

        assert reply["error"] == _INVALID_PARAMS
        assert pilot.offers == []

    def test_should_refuse_a_device_that_names_no_platform(self) -> None:
        pilot = _Pilot(domain.Call(call_id="call-1", answer_sdp="v=0"))
        params = {
            name: value for name, value in _PILOT_PARAMS.items() if name != "platform"
        }

        reply = _call(domain.LiveService(None, pilot=pilot), "start_pilot", params)

        assert reply["error"] == _INVALID_PARAMS
        assert pilot.offers == []

    @pytest.mark.parametrize(
        ("width", "height", "is_accepted"),
        [(64, 8191, True), (63, 1600, False), (720, 8192, False)],
    )
    def test_should_accept_only_picture_sizes_that_skydive_can_see(
        self, width: int, height: int, *, is_accepted: bool
    ) -> None:
        pilot = _Pilot(domain.Call(call_id="call-1", answer_sdp="v=0"))

        reply = _start_pilot(pilot, width=width, height=height)

        assert ("result" in reply) == is_accepted


_CUT_OFF_TELLING: dict[str, object] = {
    "text": "The train leaves at 9:39 🚆",
    "said": [
        {"speaker": "voice", "text": "The train leaves at", "cut_off": True},
        {"speaker": "user", "text": "Hold on."},
    ],
}


def _check(judge: domain.TellingJudge | None) -> dict[str, Any]:
    service = domain.LiveService(None, judge=judge)
    return _call(service, "check_telling", _CUT_OFF_TELLING)


class TestCheckingATelling:
    @pytest.mark.parametrize("is_told", [True, False])
    def test_should_say_whether_the_user_heard_it(self, *, is_told: bool) -> None:
        judge = _Judge(outcome=is_told)

        reply = _check(judge)

        assert reply["result"] == {"is_told": is_told}
        assert judge.tellings == [
            domain.Telling(
                "The train leaves at 9:39 🚆",
                (
                    domain.SaidLine(
                        call_context.Speaker.VOICE,
                        "The train leaves at",
                        is_cut_off=True,
                    ),
                    domain.SaidLine(call_context.Speaker.USER, "Hold on."),
                ),
            )
        ]

    @pytest.mark.parametrize(
        ("judge", "reason"),
        [
            (_Judge(outcome=domain.RefusedError("Too many")), "live_refused"),
            (_Judge(outcome=domain.TooSlowError()), "live_too_slow"),
            (None, "live_unavailable"),
        ],
    )
    def test_should_tell_the_device_why_nobody_checked(
        self, judge: domain.TellingJudge | None, reason: str
    ) -> None:
        reply = _check(judge)

        assert reply["error"]["data"]["reason"] == reason


class _DeviceChannel:
    def __init__(self) -> None:
        self.inbound = asyncio.Queue[bytes | None]()
        self.outbound = asyncio.Queue[bytes]()

    async def send_message(self, payload: bytes) -> None:
        self.outbound.put_nowait(payload)

    async def recv_message(self) -> bytes | None:
        return await self.inbound.get()

    async def close(self) -> None:
        return None

    def request(self, request_id: int, method: str, **params: object) -> None:
        request = {"jsonrpc": "2.0", "id": request_id, "method": method}
        self.inbound.put_nowait(message_codec.encode({**request, "params": params}))

    async def reply(self) -> dict[str, Any]:
        parsed: dict[str, Any] = message_codec.decode(await self.outbound.get())
        return parsed


class _SlowCalls:
    def __init__(self) -> None:
        self.started = asyncio.Event()
        self.finish = asyncio.Event()
        self.abandoned = False

    async def start(self, offer: domain.Offer) -> domain.Call:
        del offer
        self.started.set()
        try:
            await self.finish.wait()
        except asyncio.CancelledError:
            self.abandoned = True
            raise
        return domain.Call(call_id="call-1", answer_sdp="v=0")

    async def status(self) -> domain.Status:
        return _STATUS


def _serve(channel: _DeviceChannel, service: domain.LiveService) -> asyncio.Task[None]:
    live = rpc_adapter.LiveRpcAdapter(service, _NO_CHATS)
    session = jsonrpc_adapter.JsonRpcNoiseSession(
        channel,
        _handlers(live),
    )
    return asyncio.create_task(session.serve())


_SMALL_START: dict[str, object] = {
    "offer_sdp": "v=0",
    "language": "en-US",
    "agent_name": "Apollo",
}


class TestGoingOnInAChat:
    def test_should_start_the_call_with_the_earlier_messages(self) -> None:
        earlier = earlier_chat.EarlierChat(
            (earlier_chat.Line(earlier_chat.Writer.USER, "Olá 🚆"),), is_complete=False
        )
        calls = _Calls(domain.Call(call_id="call-1", answer_sdp="v=0"))

        _call(
            domain.LiveService(calls),
            "start_live",
            {**_SMALL_START, "conversation_id": "trip"},
            _Chats(earlier),
        )

        assert [offer.earlier for offer in calls.offers] == [earlier]


class TestSlowStart:
    async def test_should_answer_other_requests_while_a_call_starts(self) -> None:
        async with asyncio.timeout(5):
            channel, calls = _DeviceChannel(), _SlowCalls()
            serving = _serve(channel, domain.LiveService(calls))
            channel.request(1, "start_live", **_SMALL_START)
            await calls.started.wait()
            channel.request(2, "hello", protocol_version=rpc_domain.PROTOCOL_VERSION)
            other = await channel.reply()
            calls.finish.set()
            started = await channel.reply()
            channel.inbound.put_nowait(None)
            await serving

        assert other["id"] == 2
        assert started == {
            "jsonrpc": "2.0",
            "id": 1,
            "result": {"answer_sdp": "v=0"},
        }

    async def test_should_give_up_the_start_when_the_device_disconnects(self) -> None:
        async with asyncio.timeout(5):
            channel, calls = _DeviceChannel(), _SlowCalls()
            serving = _serve(channel, domain.LiveService(calls))
            channel.request(1, "start_live", **_SMALL_START)
            await calls.started.wait()
            channel.inbound.put_nowait(None)
            await serving

        assert calls.abandoned
        assert channel.outbound.empty()


class TestStatus:
    def test_should_tell_the_device_the_sign_in_and_the_voices(self) -> None:
        reply = _call(
            domain.LiveService(_Calls(domain.UnavailableError())), "live_status", {}
        )

        assert reply["result"] == {
            "is_signed_in": False,
            "voices": ["juniper", "sol"],
            "default_voice": "juniper",
        }

    def test_should_say_nothing_without_calls(self) -> None:
        reply = _call(domain.LiveService(None), "live_status", {})

        assert reply["error"]["data"]["reason"] == "live_unavailable"
