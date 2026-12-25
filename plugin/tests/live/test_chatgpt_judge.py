from __future__ import annotations

import asyncio
import json
from typing import TYPE_CHECKING, Any

import pytest

from apollo_plugin.live import (
    call_context,
    chatgpt_exchange,
    chatgpt_judge,
    domain,
    fast_model,
    telling_prompt,
)

if TYPE_CHECKING:
    from collections.abc import Mapping

_VOICE = call_context.Speaker.VOICE
_USER = call_context.Speaker.USER
_SAID = (
    domain.SaidLine(_VOICE, 'It leaves from "B12" at—', is_cut_off=True),
    domain.SaidLine(_USER, "Danke schön."),
)
_TELLING = domain.Telling("The private train leaves at 9:39.", _SAID)
_LONG_TELLING = domain.Telling("A long private trip.", _SAID, is_summary=True)


class _Exchange:
    def __init__(self, verdict: object, status: int = 200) -> None:
        events: list[dict[str, object]] = [
            {"type": "response.output_text.delta", "delta": json.dumps(verdict)},
            {"type": "response.completed"},
        ]
        body = "".join(f"data: {json.dumps(event)}\n\n" for event in events)
        self._reply = chatgpt_exchange.Reply(status, None, body.encode())
        self.requests: list[dict[str, Any]] = []

    def post(
        self, route: chatgpt_exchange.Route, request: Mapping[str, object]
    ) -> chatgpt_exchange.Reply:
        assert route == fast_model.route(3)
        self.requests.append(dict(request))
        return self._reply


class _Clock:
    seconds = 1000.0

    def __call__(self) -> float:
        return self.seconds


def _judge(
    exchange: chatgpt_exchange.Exchange, clock: _Clock | None = None
) -> chatgpt_judge.ChatGptJudge:
    return chatgpt_judge.ChatGptJudge(
        fast_model.FastModel(
            exchange, model=lambda: "gpt-fast", now_ms=lambda: 0, timeout_seconds=3
        ),
        monotonic_seconds=clock or _Clock(),
    )


def _was_told(verdict: object, telling: domain.Telling = _TELLING) -> bool:
    return asyncio.run(_judge(_Exchange(verdict)).was_told(telling))


class TestJudging:
    def test_should_send_the_result_and_what_was_said_only_as_data(self) -> None:
        exchange = _Exchange({"missing": ["9:39"], "told": False})

        asyncio.run(_judge(exchange).was_told(_TELLING))

        (request,) = exchange.requests
        (message,) = request["input"]
        (content,) = message["content"]
        assert request["instructions"] == telling_prompt.FULL_INSTRUCTIONS
        assert content["type"] == "input_text"
        assert json.loads(content["text"]) == {
            "result": "The private train leaves at 9:39.",
            "said": [
                {
                    "who": "assistant",
                    "text": 'It leaves from "B12" at—',
                    "cut_off": True,
                },
                {"who": "user", "text": "Danke schön."},
            ],
        }

    @pytest.mark.parametrize("told", [True, False])
    def test_should_return_whether_all_of_it_was_told(self, *, told: bool) -> None:
        assert _was_told({"missing": [], "told": told}) is told

    @pytest.mark.parametrize(
        ("outcome_told", "to_do_told"),
        [(True, True), (True, False), (False, True)],
    )
    def test_should_need_the_outcome_and_what_to_do_of_a_long_result(
        self, *, outcome_told: bool, to_do_told: bool
    ) -> None:
        verdict = {
            "to_do": "Confirm the tour",
            "outcome_told": outcome_told,
            "to_do_told": to_do_told,
        }

        assert _was_told(verdict, _LONG_TELLING) is (outcome_told and to_do_told)

    @pytest.mark.parametrize(
        "verdict", [{"missing": []}, {"missing": [], "told": "true"}, [True]]
    )
    def test_should_not_guess_from_an_unreadable_verdict(self, verdict: object) -> None:
        with pytest.raises(domain.UnavailableError):
            _was_told(verdict)


class TestLimit:
    def test_should_not_ask_chatgpt_more_than_ten_times_a_minute(self) -> None:
        exchange, clock = _Exchange({"missing": [], "told": True}), _Clock()
        judge = _judge(exchange, clock)

        async def exercise() -> None:
            for _ in range(10):
                clock.seconds += 1
                await judge.was_told(_TELLING)
            with pytest.raises(domain.RefusedError):
                await judge.was_told(_TELLING)
            clock.seconds += 51
            await judge.was_told(_TELLING)

        asyncio.run(exercise())

        assert len(exchange.requests) == 11


class TestPrivacy:
    @pytest.mark.parametrize("status", [200, 400, 401, 429, 500])
    def test_should_keep_what_was_said_out_of_logs_and_errors(
        self, status: int, caplog: pytest.LogCaptureFixture
    ) -> None:
        exchange = _Exchange({"missing": ["private"], "told": "private"}, status)

        with caplog.at_level("DEBUG"), pytest.raises(domain.LiveError) as raised:
            asyncio.run(_judge(exchange).was_told(_TELLING))

        seen = f"{caplog.text}{raised.value!r}{vars(raised.value)}{_TELLING!r}"
        assert "private" not in seen
        assert "Danke" not in seen
