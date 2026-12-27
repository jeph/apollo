from __future__ import annotations

import asyncio
import dataclasses
import json
import logging
from typing import TYPE_CHECKING, TypeVar

import pydantic

from apollo_plugin.live import chatgpt_exchange, domain

if TYPE_CHECKING:
    from collections.abc import Callable, Mapping, Sequence

DEFAULT_MODEL = "gpt-6-luna"
MODEL_SETTING = "live_check_model"

_PATH = "/backend-api/codex/responses"
_MAX_REPLY_BYTES = 1024 * 1024
_DATA = b"data:"
_TEXT_DELTA = "response.output_text.delta"
_COMPLETED = "response.completed"

_Read = TypeVar("_Read")

_LOGGER = logging.getLogger(__name__)


class _UnreadableReplyError(ValueError):
    pass


class _Event(pydantic.BaseModel):
    type: str
    delta: object = None


@dataclasses.dataclass(frozen=True)
class Task:
    name: str
    instructions: str
    schema: Mapping[str, object]


class FastModel:
    def __init__(
        self,
        exchange: chatgpt_exchange.Exchange,
        *,
        model: Callable[[], str],
        now_ms: Callable[[], int],
        timeout_seconds: float,
    ) -> None:
        self._exchange = exchange
        self._model = model
        self._now_ms = now_ms
        self._timeout_seconds = timeout_seconds
        self._route = route(timeout_seconds)

    async def ask(
        self,
        task: Task,
        content: Sequence[Mapping[str, object]],
        read: Callable[[object], _Read],
    ) -> _Read:
        request = _request(self._model(), task, content)
        try:
            async with asyncio.timeout(self._timeout_seconds):
                reply = await asyncio.to_thread(
                    self._exchange.post, self._route, request
                )
        except TimeoutError:
            _LOGGER.warning("Live %s took too long", task.name)
            raise domain.TooSlowError from None
        if reply.status not in chatgpt_exchange.SUCCESS:
            raise chatgpt_exchange.refusal(
                reply,
                self._now_ms(),
                refused_message=f"ChatGPT refused the {task.name}.",
            )
        try:
            return read(_first_object(_output(reply.body)))
        except (ValueError, RecursionError):
            _LOGGER.warning("Live %s has no readable answer", task.name)
            raise domain.UnavailableError from None


def route(timeout_seconds: float) -> chatgpt_exchange.Route:
    return chatgpt_exchange.Route(
        path=_PATH,
        timeout_seconds=timeout_seconds,
        max_reply_bytes=_MAX_REPLY_BYTES,
        headers={"Accept": "text/event-stream"},
    )


def object_schema(properties: dict[str, object]) -> dict[str, object]:
    return {
        "type": "object",
        "properties": properties,
        "required": list(properties),
        "additionalProperties": False,
    }


def _request(
    model: str, task: Task, content: Sequence[Mapping[str, object]]
) -> dict[str, object]:
    return {
        "model": model,
        "instructions": task.instructions,
        "input": [{"type": "message", "role": "user", "content": list(content)}],
        "reasoning": {"effort": "none"},
        "text": {
            "format": {
                "type": "json_schema",
                "name": task.name,
                "strict": True,
                "schema": task.schema,
            }
        },
        "store": False,
        "stream": True,
    }


def _output(body: bytes) -> str:
    if len(body) > _MAX_REPLY_BYTES:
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
