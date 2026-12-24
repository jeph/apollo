from __future__ import annotations

import dataclasses
from typing import Literal, Protocol

type Role = Literal["user", "assistant"]


class IdGenerator(Protocol):
    def next_id(self, prefix: str) -> str: ...


@dataclasses.dataclass(frozen=True)
class Span:
    start_ms: int
    end_ms: int


@dataclasses.dataclass(frozen=True)
class SessionStarted:
    session_id: str
    expires_at: int


@dataclasses.dataclass(frozen=True)
class TranscriptAdded:
    item_id: str
    role: Role
    text: str
    span: Span


@dataclasses.dataclass(frozen=True)
class TurnCreated:
    turn_id: str
    role: Role
    transcript: str
    span: Span


@dataclasses.dataclass(frozen=True)
class TurnDelta:
    turn_id: str
    delta: str
    span: Span


@dataclasses.dataclass(frozen=True)
class TurnDone:
    turn_id: str
    role: Role
    transcript: str
    span: Span


@dataclasses.dataclass(frozen=True)
class HandedOver:
    item_id: str
    handoff_number: int
    request: str
    user_turn_id: str
    offset_ms: int


@dataclasses.dataclass(frozen=True)
class Appended:
    delegation_id: str | None
    span: Span


@dataclasses.dataclass(frozen=True)
class InputPaused:
    pass


@dataclasses.dataclass(frozen=True)
class InputResumed:
    pass


@dataclasses.dataclass(frozen=True)
class CommandRejected:
    event_id: str
    message: str
    param: str
    client_event_id: str | None


@dataclasses.dataclass(frozen=True)
class UsageUpdated:
    audio_duration_ms: int


@dataclasses.dataclass(frozen=True)
class SessionClosed:
    reason: str
    audio_duration_ms: int


type SessionNews = (
    SessionStarted | InputPaused | InputResumed | UsageUpdated | SessionClosed
)

type Event = (
    TranscriptAdded
    | TurnCreated
    | TurnDelta
    | TurnDone
    | HandedOver
    | Appended
    | CommandRejected
    | SessionNews
)


@dataclasses.dataclass(frozen=True)
class Append:
    delegation_id: str | None
    text: str
    is_speakable: bool
    client_event_id: str | None = None


@dataclasses.dataclass(frozen=True)
class PauseInput:
    pass


@dataclasses.dataclass(frozen=True)
class ResumeInput:
    pass


@dataclasses.dataclass(frozen=True)
class Close:
    pass


@dataclasses.dataclass(frozen=True)
class Invalid:
    message: str
    param: str
    client_event_id: str | None = None


type Command = Append | PauseInput | ResumeInput | Close | Invalid
