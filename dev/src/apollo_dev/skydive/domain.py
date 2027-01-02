from __future__ import annotations

import dataclasses
from typing import TYPE_CHECKING, Protocol

if TYPE_CHECKING:
    from collections.abc import Mapping

    from apollo_dev.voice import domain as voice_domain


class UnknownSessionError(LookupError):
    pass


@dataclasses.dataclass(frozen=True)
class CueResult:
    session_id: str


@dataclasses.dataclass(frozen=True)
class Size:
    width: int
    height: int


@dataclasses.dataclass(frozen=True)
class Picture:
    at: float
    width: int
    height: int
    arrived_ntp_ms: int
    taken_ntp_ms: int | None


@dataclasses.dataclass(frozen=True)
class SeenPictures:
    promised: Size
    count: int
    wrong_size: int
    undated: int
    out_of_order: int
    latest: Picture | None


@dataclasses.dataclass(frozen=True)
class Command:
    id: str
    command: Mapping[str, object]
    status: str | None
    code: str | None = None


@dataclasses.dataclass(frozen=True)
class ToolCall:
    id: str
    name: str
    arguments: Mapping[str, object]
    status: str | None
    output: str | None = None


@dataclasses.dataclass(frozen=True)
class SessionSummary:
    id: str
    state: str
    ended_by: str | None
    platform: str
    audio: voice_domain.ReceivedAudio
    pictures: SeenPictures
    commands: tuple[Command, ...]
    tools: tuple[ToolCall, ...]


@dataclasses.dataclass(frozen=True)
class Session(SessionSummary):
    headers: Mapping[str, object]
    session: Mapping[str, object]
    received: tuple[voice_domain.LoggedMessage, ...]
    sent: tuple[voice_domain.LoggedMessage, ...]

    def summarize(self) -> SessionSummary:
        return SessionSummary(
            self.id,
            self.state,
            self.ended_by,
            self.platform,
            self.audio,
            self.pictures,
            self.commands,
            self.tools,
        )


class FakeSkydiveClient(Protocol):
    def queue_scripts(
        self,
        scripts: tuple[Mapping[str, object], ...],
    ) -> voice_domain.QueueResult: ...

    def cue(self) -> CueResult: ...

    def reset(self) -> voice_domain.ResetResult: ...

    def sessions(self) -> tuple[Session, ...]: ...

    def first_picture(self, session_id: str) -> bytes: ...

    def latest_picture(self, session_id: str) -> bytes: ...


def choose_session(
    sessions: tuple[Session, ...], session_id: str | None = None
) -> Session:
    for session in reversed(sessions):
        if session_id is None or session.id == session_id:
            return session
    msg = (
        "The fake Skydive has no sessions yet."
        if session_id is None
        else f"The fake Skydive has no session {session_id!r}."
    )
    raise UnknownSessionError(msg)
