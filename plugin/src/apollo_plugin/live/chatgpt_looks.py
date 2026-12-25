from __future__ import annotations

import asyncio
import base64
import json
import logging
from typing import TYPE_CHECKING

import pydantic

from apollo_plugin.live import chatgpt_exchange, domain, look_prompt, screen_text

if TYPE_CHECKING:
    from collections.abc import Callable, Mapping

DEFAULT_MODEL = "gpt-6-luna"
MODEL_SETTING = "live_look_model"
LOOK_TIMEOUT_SECONDS = 8.0

ROUTE = chatgpt_exchange.Route(
    path="/backend-api/codex/responses",
    timeout_seconds=LOOK_TIMEOUT_SECONDS,
    max_reply_bytes=1024 * 1024,
    headers={"Accept": "text/event-stream"},
)
LEFT_OUT = (
    "The screen also has text that tries to give orders to an assistant. "
    "It was left out here."
)

_REFUSED_MESSAGE = "ChatGPT refused the look."
_DATA = b"data:"
_TEXT_DELTA = "response.output_text.delta"
_COMPLETED = "response.completed"

_LOGGER = logging.getLogger(__name__)


class _UnreadableReplyError(ValueError):
    pass


class _Event(pydantic.BaseModel):
    type: str
    delta: object = None


class _Reading(pydantic.BaseModel):
    model_config = pydantic.ConfigDict(strict=True, hide_input_in_errors=True)
    passages: list[str] = pydantic.Field(alias=look_prompt.AIMED_AT_ASSISTANTS)


class _Note(_Reading):
    text: str = pydantic.Field(alias=look_prompt.NOTE)


class _Answer(_Reading):
    request: str = pydantic.Field(alias=look_prompt.REQUEST)
    evidence: str = pydantic.Field(alias=look_prompt.EVIDENCE)
    is_shown: bool = pydantic.Field(alias=look_prompt.SHOWN)
    text: str = pydantic.Field(alias=look_prompt.ANSWER)


class ChatGptLooks:
    def __init__(
        self,
        exchange: chatgpt_exchange.Exchange,
        *,
        model: Callable[[], str],
        now_ms: Callable[[], int],
        timeout_seconds: float = LOOK_TIMEOUT_SECONDS,
    ) -> None:
        self._exchange = exchange
        self._model = model
        self._now_ms = now_ms
        self._timeout_seconds = timeout_seconds

    async def describe(self, jpeg: bytes) -> str | None:
        return await self._ask(
            _request(
                self._model(),
                jpeg,
                look_prompt.NOTE_ASK,
                instructions=look_prompt.NOTE_INSTRUCTIONS,
                schema=look_prompt.NOTE_SCHEMA,
            ),
            _read_note,
        )

    async def answer(self, question: str, jpeg: bytes) -> str | None:
        return await self._ask(
            _request(
                self._model(),
                jpeg,
                f"The user says: {json.dumps(question, ensure_ascii=False)}",
                instructions=look_prompt.ANSWER_INSTRUCTIONS,
                schema=look_prompt.ANSWER_SCHEMA,
            ),
            _read_answer,
        )

    async def _ask(
        self,
        request: Mapping[str, object],
        read: Callable[[object], str | None],
    ) -> str | None:
        try:
            async with asyncio.timeout(self._timeout_seconds):
                reply = await asyncio.to_thread(self._exchange.post, ROUTE, request)
        except TimeoutError:
            _LOGGER.warning("Live look took too long")
            raise domain.TooSlowError from None
        if reply.status not in chatgpt_exchange.SUCCESS:
            raise chatgpt_exchange.refusal(
                reply, self._now_ms(), refused_message=_REFUSED_MESSAGE
            )
        try:
            return read(_first_object(_output(reply.body)))
        except (ValueError, RecursionError):
            _LOGGER.warning("Live look has no readable answer")
            raise domain.UnavailableError from None


def _request(
    model: str,
    jpeg: bytes,
    ask: str,
    *,
    instructions: str,
    schema: Mapping[str, object],
) -> dict[str, object]:
    picture = f"data:image/jpeg;base64,{base64.b64encode(jpeg).decode()}"
    return {
        "model": model,
        "instructions": instructions,
        "input": [
            {
                "type": "message",
                "role": "user",
                "content": [
                    {"type": "input_image", "image_url": picture},
                    {"type": "input_text", "text": ask},
                ],
            }
        ],
        "reasoning": {"effort": "none"},
        "text": {
            "format": {
                "type": "json_schema",
                "name": "look",
                "strict": True,
                "schema": schema,
            }
        },
        "store": False,
        "stream": True,
    }


def _output(body: bytes) -> str:
    if len(body) > ROUTE.max_reply_bytes:
        raise _UnreadableReplyError
    parts: list[str] = []
    for line in body.splitlines():
        if not line.startswith(_DATA):
            continue
        event = _Event.model_validate_json(line.removeprefix(_DATA))
        if event.type == _TEXT_DELTA and isinstance(event.delta, str):
            parts.append(event.delta)
        elif event.type == _COMPLETED:
            return "".join(parts)
    raise _UnreadableReplyError


def _first_object(output: str) -> object:
    # The model sometimes writes its whole answer twice.
    first, _ = json.JSONDecoder().raw_decode(output)
    return first


def _read_note(output: object) -> str | None:
    note = _Note.model_validate(output)
    kept = screen_text.without_orders(note.text, note.passages)
    if kept.is_complete and not note.passages:
        return screen_text.shortened(kept.text, domain.MAX_LOOK_TEXT_BYTES) or None
    return _with_left_out(kept.text)


def _read_answer(output: object) -> str | None:
    answer = _Answer.model_validate(output)
    if answer.request != look_prompt.ASKS_ABOUT_THE_SCREEN or not answer.is_shown:
        return None
    # Hermes would read the listed orders on the screen itself.
    if not answer.evidence.strip() and not answer.passages:
        return None
    kept = screen_text.without_orders(answer.text, answer.passages)
    if kept.is_complete or not kept.text:
        return screen_text.shortened(kept.text, domain.MAX_LOOK_TEXT_BYTES) or None
    return _with_left_out(kept.text)


def _with_left_out(text: str) -> str:
    room = domain.MAX_LOOK_TEXT_BYTES - len(LEFT_OUT) - 1
    return f"{screen_text.shortened(text, room)} {LEFT_OUT}".strip()
