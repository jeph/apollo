from __future__ import annotations

import dataclasses
from typing import Protocol


class SchemaError(ValueError):
    pass


class TransportError(RuntimeError):
    pass


@dataclasses.dataclass(frozen=True)
class ToolCall:
    id: str
    name: str
    arguments: str


@dataclasses.dataclass(frozen=True)
class ScriptedReply:
    content: str = ""
    reasoning_content: str = ""
    tool_calls: tuple[ToolCall, ...] = ()
    finish_reason: str = "stop"
    status_code: int = 200
    error_message: str = ""
    chunk_size: int = 0
    chunk_delay_ms: int = 0


@dataclasses.dataclass(frozen=True)
class LlmHealth:
    status: str
    model: str


@dataclasses.dataclass(frozen=True)
class ModelInfo:
    id: str
    object: str
    owned_by: str


@dataclasses.dataclass(frozen=True)
class QueueResult:
    queued: int


@dataclasses.dataclass(frozen=True)
class ResetResult:
    status: str


@dataclasses.dataclass(frozen=True)
class RecordedMessage:
    role: str
    content: str


@dataclasses.dataclass(frozen=True)
class RecordedRequest:
    model: str
    stream: bool
    messages: tuple[RecordedMessage, ...]


class FakeLlmClient(Protocol):
    def health(self) -> LlmHealth: ...

    def models(self) -> tuple[ModelInfo, ...]: ...

    def queue_replies(self, replies: tuple[ScriptedReply, ...]) -> QueueResult: ...

    def recorded_requests(self) -> tuple[RecordedRequest, ...]: ...

    def reset(self) -> ResetResult: ...


class LlmController:
    def __init__(self, client: FakeLlmClient) -> None:
        self._client = client

    def health(self) -> LlmHealth:
        return self._client.health()

    def models(self) -> tuple[ModelInfo, ...]:
        return self._client.models()

    def queue_replies(self, replies: tuple[ScriptedReply, ...]) -> QueueResult:
        if not replies:
            msg = "At least one scripted reply is required."
            raise SchemaError(msg)
        return self._client.queue_replies(replies)

    def recorded_requests(self) -> tuple[RecordedRequest, ...]:
        return self._client.recorded_requests()

    def reset(self) -> ResetResult:
        return self._client.reset()
