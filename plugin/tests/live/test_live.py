from __future__ import annotations

import asyncio
from typing import Any

import pytest

from apollo_plugin.live import call_context, domain, rpc_adapter
from apollo_plugin.rpc import domain as rpc_domain
from apollo_plugin.rpc import jsonrpc_adapter, message_codec

_LARGE_OFFER = "v=0\r\n" + "a=candidate:1 1 udp 1 192.0.2.7 9 typ host\r\n" * 1000
_LARGE_ANSWER = "v=0\r\n" + "a=candidate:2 1 udp 1 192.0.2.8 9 typ host\r\n" * 1000
_LARGE_JPEG = b"\xff\xd8\xff".ljust(1024 * 1024, b"\x07")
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


class _Screens:
    def __init__(self, outcome: str | domain.LiveError | None) -> None:
        self._outcome = outcome
        self.looks: list[domain.Look] = []

    async def describe(self, jpeg: bytes, *, agent_name: str) -> str | None:
        return self._look(domain.Look(jpeg, agent_name=agent_name))

    async def answer(
        self, question: str, jpeg: bytes, *, agent_name: str
    ) -> str | None:
        return self._look(domain.Look(jpeg, question, agent_name))

    def _look(self, look: domain.Look) -> str | None:
        self.looks.append(look)
        if isinstance(self._outcome, domain.LiveError):
            raise self._outcome
        return self._outcome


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


def _call(
    service: domain.LiveService,
    method: str,
    params: dict[str, object],
    *,
    paired: bool = True,
) -> dict[str, Any]:
    live = rpc_adapter.LiveRpcAdapter(service)
    session = jsonrpc_adapter.JsonRpcNoiseSession(
        _ClosedChannel(),
        rpc_domain.CoreRpcService(
            plugin_version="0.1.0",
            handlers=rpc_domain.RpcHandlers(live_handler=live if paired else None),
        ),
    )
    request = {"jsonrpc": "2.0", "id": 1, "method": method, "params": params}
    reply = asyncio.run(session.handle_raw_message(message_codec.encode(request)))
    assert reply is not None
    return message_codec.decode(reply)


def _start(
    calls: domain.CallStarter | None,
    *,
    conversation_id: str = "trip",
    paired: bool = True,
) -> dict[str, Any]:
    return _call(
        domain.LiveService(calls),
        "start_live",
        {
            "conversation_id": conversation_id,
            "offer_sdp": _LARGE_OFFER,
            "voice": "marin",
        },
        paired=paired,
    )


class TestStartingACall:
    def test_should_return_the_answer_to_a_large_offer(self) -> None:
        calls = _Calls(domain.Call(call_id="call-1", answer_sdp=_LARGE_ANSWER))

        reply = _start(calls)

        assert reply == {
            "jsonrpc": "2.0",
            "id": 1,
            "result": {"call_id": "call-1", "answer_sdp": _LARGE_ANSWER},
        }
        assert calls.offers == [
            domain.Offer(conversation_id="trip", sdp=_LARGE_OFFER, voice="marin")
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
                _Calls(
                    domain.UsedUpError(
                        resets_at_ms=_RESETS_AT_MS, message="Voice is back at 6 😴"
                    )
                ),
                {
                    "code": -32008,
                    "message": "Voice allowance used up",
                    "data": {
                        "reason": "live_used_up",
                        "resets_at_ms": _RESETS_AT_MS,
                        "provider_message": "Voice is back at 6 😴",
                    },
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
            "used up with a message",
            "used up",
            "refused",
            "unreachable",
            "not set up",
        ],
    )
    def test_should_tell_the_phone_why_no_call_started(
        self, calls: domain.CallStarter | None, error: dict[str, Any]
    ) -> None:
        expected = {
            **error,
            "data": {
                "details": "Request failed",
                "min_protocol_version": None,
                "max_protocol_version": None,
                **error["data"],
            },
        }

        reply = _start(calls)

        assert reply == {"jsonrpc": "2.0", "id": 1, "error": expected}

    def test_should_shorten_a_long_provider_message(self) -> None:
        reply = _start(_Calls(domain.RefusedError(f" {'é' * 5000}\n")))

        assert reply["error"]["data"]["provider_message"] == "é" * 300

    @pytest.mark.parametrize("conversation_id", ["", "../trip", "inbox"])
    def test_should_not_start_a_call_for_an_invalid_conversation(
        self, conversation_id: str
    ) -> None:
        calls = _Calls(domain.Call(call_id="call-1", answer_sdp=_LARGE_ANSWER))

        reply = _start(calls, conversation_id=conversation_id)

        assert reply["error"]["data"]["reason"] == "invalid_params"
        assert calls.offers == []

    def test_should_refuse_an_unpaired_phone(self) -> None:
        reply = _start(None, paired=False)

        assert reply["error"]["data"]["reason"] == "unauthorized"


class TestLookingAtTheScreen:
    @pytest.mark.parametrize(
        "text", ["She wants the blue folder 📁", None], ids=["text", "for Hermes"]
    )
    def test_should_answer_from_a_large_picture(self, text: str | None) -> None:
        screens = _Screens(text)

        reply = _call(
            domain.LiveService(None, screens),
            "look_at_screen",
            {"data": _LARGE_JPEG, "question": "What does she want?"},
        )

        assert reply["result"] == ({} if text is None else {"text": text})
        assert screens.looks == [domain.Look(_LARGE_JPEG, "What does she want?")]

    def test_should_look_for_the_agent_by_the_name_the_user_gave_it(self) -> None:
        screens = _Screens("A chat")

        _call(
            domain.LiveService(None, screens),
            "look_at_screen",
            {"data": _LARGE_JPEG, "agent_name": "Jarvis"},
        )

        assert screens.looks == [domain.Look(_LARGE_JPEG, agent_name="Jarvis")]

    @pytest.mark.parametrize(
        ("error", "reason"),
        [
            (domain.NotSignedInError(), "live_not_signed_in"),
            (domain.UsedUpError(resets_at_ms=_RESETS_AT_MS), "live_used_up"),
            (domain.RefusedError("No such model"), "live_refused"),
            (domain.TooSlowError(), "live_too_slow"),
            (domain.UnavailableError(), "live_unavailable"),
        ],
        ids=lambda value: value if isinstance(value, str) else "",
    )
    def test_should_tell_the_phone_why_a_look_failed(
        self, error: domain.LiveError, reason: str
    ) -> None:
        reply = _call(
            domain.LiveService(None, _Screens(error)),
            "look_at_screen",
            {"data": b"\xff\xd8\xff\x00\x01"},
        )

        assert reply["error"]["data"]["reason"] == reason

    def test_should_refuse_an_unpaired_phone(self) -> None:
        reply = _call(
            domain.LiveService(None),
            "look_at_screen",
            {"data": b"\xff\xd8\xff\x00\x01"},
            paired=False,
        )

        assert reply["error"]["data"]["reason"] == "unauthorized"


_CUT_OFF_TELLING: dict[str, object] = {
    "text": "The train leaves at 9:39 🚆",
    "said": [
        {"speaker": "voice", "text": "The train leaves at", "cut_off": True},
        {"speaker": "user", "text": "Hold on."},
    ],
}


def _check(judge: domain.TellingJudge | None, *, paired: bool = True) -> dict[str, Any]:
    service = domain.LiveService(None, judge=judge)
    return _call(service, "check_telling", _CUT_OFF_TELLING, paired=paired)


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
    def test_should_tell_the_phone_why_nobody_checked(
        self, judge: domain.TellingJudge | None, reason: str
    ) -> None:
        reply = _check(judge)

        assert reply["error"]["data"]["reason"] == reason

    def test_should_refuse_an_unpaired_phone(self) -> None:
        reply = _check(None, paired=False)

        assert reply["error"]["data"]["reason"] == "unauthorized"


class _PhoneChannel:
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
        self.started.set()
        try:
            await self.finish.wait()
        except asyncio.CancelledError:
            self.abandoned = True
            raise
        return domain.Call(call_id=offer.conversation_id, answer_sdp="v=0")

    async def status(self) -> domain.Status:
        return _STATUS


class _SlowScreens:
    def __init__(self) -> None:
        self.finish = asyncio.Event()

    async def describe(self, jpeg: bytes, *, agent_name: str) -> str | None:
        await self.finish.wait()
        return f"{len(jpeg)} bytes for {agent_name}"

    async def answer(
        self, question: str, jpeg: bytes, *, agent_name: str
    ) -> str | None:
        raise AssertionError(question, jpeg, agent_name)


def _serve(channel: _PhoneChannel, service: domain.LiveService) -> asyncio.Task[None]:
    live = rpc_adapter.LiveRpcAdapter(service)
    session = jsonrpc_adapter.JsonRpcNoiseSession(
        channel,
        rpc_domain.CoreRpcService(
            plugin_version="0.1.0", handlers=rpc_domain.RpcHandlers(live_handler=live)
        ),
    )
    return asyncio.create_task(session.serve())


class TestSlowStart:
    def test_should_answer_other_requests_while_a_call_starts(self) -> None:
        async def exercise() -> tuple[dict[str, Any], dict[str, Any]]:
            channel, calls = _PhoneChannel(), _SlowCalls()
            serving = _serve(channel, domain.LiveService(calls))
            channel.request(1, "start_live", conversation_id="trip", offer_sdp="v=0")
            await calls.started.wait()
            channel.request(2, "hello", protocol_version=rpc_domain.PROTOCOL_VERSION)
            other = await channel.reply()
            calls.finish.set()
            started = await channel.reply()
            channel.inbound.put_nowait(None)
            await serving
            return other, started

        other, started = asyncio.run(asyncio.wait_for(exercise(), 5))

        assert other["id"] == 2
        assert started == {
            "jsonrpc": "2.0",
            "id": 1,
            "result": {"call_id": "trip", "answer_sdp": "v=0"},
        }

    def test_should_give_up_the_start_when_the_phone_disconnects(self) -> None:
        async def exercise() -> tuple[bool, bool]:
            channel, calls = _PhoneChannel(), _SlowCalls()
            serving = _serve(channel, domain.LiveService(calls))
            channel.request(1, "start_live", conversation_id="trip", offer_sdp="v=0")
            await calls.started.wait()
            channel.inbound.put_nowait(None)
            await serving
            return calls.abandoned, channel.outbound.empty()

        assert asyncio.run(asyncio.wait_for(exercise(), 5)) == (True, True)


class TestStatus:
    def test_should_tell_the_phone_the_sign_in_and_the_voices(self) -> None:
        reply = _call(
            domain.LiveService(_Calls(domain.UnavailableError())), "live_status", {}
        )

        assert reply["result"] == {
            "is_signed_in": False,
            "voices": ["juniper", "sol"],
            "default_voice": "juniper",
        }

    @pytest.mark.parametrize(
        ("paired", "reason"),
        [(True, "live_unavailable"), (False, "unauthorized")],
        ids=["not set up", "unpaired phone"],
    )
    def test_should_say_nothing_without_calls(
        self, *, paired: bool, reason: str
    ) -> None:
        reply = _call(domain.LiveService(None), "live_status", {}, paired=paired)

        assert reply["error"]["data"]["reason"] == reason


class TestSlowLooks:
    def test_should_check_a_telling_while_many_looks_are_running(self) -> None:
        async def exercise() -> dict[str, Any]:
            channel, screens = _PhoneChannel(), _SlowScreens()
            judge = _Judge(outcome=True)
            serving = _serve(channel, domain.LiveService(None, screens, judge))
            for look in range(4):
                channel.request(look, "look_at_screen", data=b"\xff\xd8\xff\x00\x01")
            channel.request(4, "check_telling", **_CUT_OFF_TELLING)
            checked = await channel.reply()
            screens.finish.set()
            channel.inbound.put_nowait(None)
            await serving
            return checked

        checked = asyncio.run(asyncio.wait_for(exercise(), 5))

        assert checked == {"jsonrpc": "2.0", "id": 4, "result": {"is_told": True}}


class TestAvailability:
    @pytest.mark.parametrize(
        ("calls", "extra"),
        [
            (_Calls(domain.UnavailableError()), {"can_start_live": True}),
            (None, {}),
        ],
        ids=["set up", "not set up"],
    )
    def test_should_only_mention_live_in_hello_when_it_is_set_up(
        self, calls: domain.CallStarter | None, extra: dict[str, bool]
    ) -> None:
        version = rpc_domain.PROTOCOL_VERSION

        reply = _call(domain.LiveService(calls), "hello", {"protocol_version": version})

        assert reply["result"] == {
            "protocol_version": version,
            "plugin_version": "0.1.0",
            "min_protocol_version": version,
            "max_protocol_version": version,
            **extra,
        }
