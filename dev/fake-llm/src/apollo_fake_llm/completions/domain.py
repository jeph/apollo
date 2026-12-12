from __future__ import annotations

import collections
import dataclasses
import threading
from typing import Protocol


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


class Clock(Protocol):
    def now_unix_seconds(self) -> int: ...


class IdGenerator(Protocol):
    def next_completion_id(self) -> str: ...


DEFAULT_REPLY = ScriptedReply(content="Fake LLM reply.")


def split_chunks(text: str, chunk_size: int) -> tuple[str, ...]:
    if not text:
        return ()
    if chunk_size <= 0 or chunk_size >= len(text):
        return (text,)
    return tuple(text[i : i + chunk_size] for i in range(0, len(text), chunk_size))


class CompletionEngine:
    def __init__(
        self,
        clock: Clock,
        id_generator: IdGenerator,
        default_reply: ScriptedReply = DEFAULT_REPLY,
    ) -> None:
        self._clock = clock
        self._id_generator = id_generator
        self._default_reply = default_reply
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
            reply = self._queue.popleft() if self._queue else self._default_reply
            completion_id = self._id_generator.next_completion_id()
            created = self._clock.now_unix_seconds()
        return CompletionResult(
            completion_id=completion_id,
            created=created,
            model=request.model,
            reply=reply,
        )
