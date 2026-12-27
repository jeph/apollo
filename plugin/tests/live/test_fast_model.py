from __future__ import annotations

import asyncio
import json
import threading
from typing import TYPE_CHECKING, Any

import pydantic
import pytest

from apollo_plugin.live import chatgpt_exchange, domain, fast_model

if TYPE_CHECKING:
    from collections.abc import Mapping

_NOW_MS = 1_797_000_000_000
_TIMEOUT_SECONDS = 5.0
_SCHEMA = fast_model.object_schema({"answer": {"type": "string"}})
_TASK = fast_model.Task("summary", "Summarize it.", _SCHEMA)
_CONTENT = [{"type": "input_text", "text": "private-words"}]


class _Exchange:
    def __init__(self, reply: chatgpt_exchange.Reply) -> None:
        self._reply = reply
        self.requests: list[dict[str, Any]] = []

    def post(
        self, route: chatgpt_exchange.Route, request: Mapping[str, object]
    ) -> chatgpt_exchange.Reply:
        assert route == fast_model.route(_TIMEOUT_SECONDS)
        self.requests.append(dict(request))
        return self._reply


class _StuckExchange:
    def __init__(self) -> None:
        self.release = threading.Event()

    def post(
        self, route: chatgpt_exchange.Route, request: Mapping[str, object]
    ) -> chatgpt_exchange.Reply:
        self.release.wait(5)
        return _raw(f"{route}{request}".encode())


class _Summary(pydantic.BaseModel):
    model_config = pydantic.ConfigDict(strict=True, hide_input_in_errors=True)
    answer: str


def _raw(body: bytes, status: int = 200) -> chatgpt_exchange.Reply:
    return chatgpt_exchange.Reply(status=status, location=None, body=body)


def _events(*events: Mapping[str, object]) -> bytes:
    lines = [f"event: {event['type']}\ndata: {json.dumps(event)}\n" for event in events]
    return "\n".join(lines).encode()


def _written(output: str) -> chatgpt_exchange.Reply:
    middle = len(output) // 2
    return _raw(
        _events(
            {"type": "response.created", "response": {"output": []}},
            {"type": "response.output_text.delta", "delta": output[:middle]},
            {"type": "response.output_text.delta", "delta": output[middle:]},
            {"type": "response.output_text.done", "text": output},
            {"type": "response.completed", "response": {"output": []}},
        )
    )


def _read(output: object) -> str:
    return _Summary.model_validate(output).answer


async def _summarize(
    exchange: chatgpt_exchange.Exchange, timeout_seconds: float = _TIMEOUT_SECONDS
) -> str:
    model = fast_model.FastModel(
        exchange,
        model=lambda: "gpt-fast",
        now_ms=lambda: _NOW_MS,
        timeout_seconds=timeout_seconds,
    )
    return await model.ask(_TASK, _CONTENT, _read)


def _ask(reply: chatgpt_exchange.Reply) -> str:
    return asyncio.run(_summarize(_Exchange(reply)))


class TestAsking:
    async def test_should_ask_for_the_shape_of_the_answer_and_store_nothing(
        self,
    ) -> None:
        exchange = _Exchange(_written('{"answer": "Ja 🚲"}'))

        answer = await _summarize(exchange)

        assert answer == "Ja 🚲"
        assert exchange.requests == [
            {
                "model": "gpt-fast",
                "instructions": "Summarize it.",
                "input": [
                    {
                        "type": "message",
                        "role": "user",
                        "content": [{"type": "input_text", "text": "private-words"}],
                    }
                ],
                "reasoning": {"effort": "none"},
                "text": {
                    "format": {
                        "type": "json_schema",
                        "name": "summary",
                        "strict": True,
                        "schema": {
                            "type": "object",
                            "properties": {"answer": {"type": "string"}},
                            "required": ["answer"],
                            "additionalProperties": False,
                        },
                    }
                },
                "store": False,
                "stream": True,
            }
        ]

    def test_should_read_only_the_first_of_two_answers(self) -> None:
        assert _ask(_written('{"answer": "One"}{"answer": "Two"}')) == "One"


class TestFailures:
    @pytest.mark.parametrize(
        "reply",
        [
            _raw(b"<html>Just a moment...</html>"),
            _raw(b""),
            _raw(b"data: not json\n"),
            _raw(
                _events(
                    {"type": "response.output_text.delta", "delta": '{"answer": "Y"}'},
                    {"type": "response.incomplete", "response": {}},
                )
            ),
            _raw(_events({"type": "response.failed", "response": {}})),
            _raw(b":" * (1024 * 1024) + b"\n" + _written('{"answer": "Yes."}').body),
            _written('{"answer": "Ye'),
            _written("Yes."),
            _written("[" * 100_000),
            _written('{"answer": true}'),
            _raw(b"", status=503),
        ],
        ids=[
            "web page",
            "empty",
            "broken event",
            "cut off",
            "failed",
            "too large",
            "half an answer",
            "no object",
            "deeply nested",
            "wrong type",
            "server error",
        ],
    )
    def test_should_be_unavailable_without_a_whole_answer(
        self, reply: chatgpt_exchange.Reply
    ) -> None:
        with pytest.raises(domain.UnavailableError):
            _ask(reply)

    async def test_should_stop_waiting_for_a_slow_model(self) -> None:
        exchange = _StuckExchange()

        try:
            with pytest.raises(domain.TooSlowError):
                await _summarize(exchange, timeout_seconds=0.02)
        finally:
            exchange.release.set()

    def test_should_say_when_the_allowance_is_back(self) -> None:
        body = {"error": {"type": "usage_limit_reached", "resets_in_seconds": 90}}

        with pytest.raises(domain.UsedUpError) as raised:
            _ask(_raw(json.dumps(body).encode(), status=429))

        assert raised.value.resets_at_ms == _NOW_MS + 90_000

    def test_should_ask_for_a_sign_in_when_the_login_is_rejected(self) -> None:
        with pytest.raises(domain.NotSignedInError):
            _ask(_raw(b"{}", status=401))


class TestPrivacy:
    @pytest.mark.parametrize("status", [200, 400, 401, 429, 500])
    def test_should_keep_words_and_answers_out_of_logs_and_errors(
        self, status: int, caplog: pytest.LogCaptureFixture
    ) -> None:
        body = _written('{"unknown": "private-answer"}').body

        with caplog.at_level("DEBUG"), pytest.raises(domain.LiveError) as raised:
            _ask(_raw(body, status=status))

        assert "private" not in f"{caplog.text}{raised.value!r}{vars(raised.value)}"
        assert raised.value.__cause__ is None
