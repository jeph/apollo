from __future__ import annotations

import collections
import dataclasses
import itertools
import threading
from typing import TYPE_CHECKING

if TYPE_CHECKING:
    from collections.abc import Callable


@dataclasses.dataclass(frozen=True)
class ToolCallSpec:
    id: str
    name: str
    arguments: str


@dataclasses.dataclass(frozen=True)
class ScriptedReply:
    content: str = ""
    reasoning_content: str = ""
    tool_calls: tuple[ToolCallSpec, ...] = ()
    finish_reason: str = "stop"
    status_code: int = 200
    error_message: str = ""
    chunk_size: int = 0
    chunk_delay_ms: int = 0


@dataclasses.dataclass(frozen=True)
class ChatMessage:
    role: str
    content: str


@dataclasses.dataclass(frozen=True)
class CompletionRequest:
    model: str
    messages: tuple[ChatMessage, ...]
    stream: bool


@dataclasses.dataclass(frozen=True)
class CompletionResult:
    completion_id: str
    created: int
    model: str
    reply: ScriptedReply


DEFAULT_REPLY = ScriptedReply(content="Fake LLM reply.")


def split_chunks(text: str, chunk_size: int) -> tuple[str, ...]:
    size = chunk_size if chunk_size > 0 else max(len(text), 1)
    return tuple(text[i : i + size] for i in range(0, len(text), size))


class CompletionEngine:
    def __init__(self, now_unix_seconds: Callable[[], int]) -> None:
        self._now_unix_seconds = now_unix_seconds
        self._completion_numbers = itertools.count(1)
        self._queue: collections.deque[ScriptedReply] = collections.deque()
        self._requests: list[CompletionRequest] = []
        self._lock = threading.Lock()

    def enqueue(self, replies: tuple[ScriptedReply, ...]) -> int:
        with self._lock:
            self._queue.extend(replies)
            return len(self._queue)

    def reset(self) -> None:
        with self._lock:
            self._queue.clear()
            self._requests.clear()

    def recorded_requests(self) -> tuple[CompletionRequest, ...]:
        with self._lock:
            return tuple(self._requests)

    def handle(self, request: CompletionRequest) -> CompletionResult:
        with self._lock:
            self._requests.append(request)
            reply = self._queue.popleft() if self._queue else DEFAULT_REPLY
            completion_id = f"chatcmpl-fake-{next(self._completion_numbers)}"
            created = self._now_unix_seconds()
        return CompletionResult(
            completion_id=completion_id,
            created=created,
            model=request.model,
            reply=reply,
        )
