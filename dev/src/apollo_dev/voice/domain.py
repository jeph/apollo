from __future__ import annotations

import dataclasses
from typing import TYPE_CHECKING, Literal, Protocol

from apollo_dev.fakes import domain as fakes_domain

if TYPE_CHECKING:
    from collections.abc import Mapping


type LookKind = Literal["note", "question", "telling"]
LOOK_KINDS: tuple[LookKind, ...] = ("note", "question", "telling")


class UnknownCallError(LookupError):
    pass


@dataclasses.dataclass(frozen=True)
class VoiceHealth:
    status: str


@dataclasses.dataclass(frozen=True)
class QueueResult:
    queued: int


@dataclasses.dataclass(frozen=True)
class ResetResult:
    status: str


@dataclasses.dataclass(frozen=True)
class CueResult:
    call_id: str


@dataclasses.dataclass(frozen=True)
class Allowance:
    used_percent: int
    resets_at: int | None = None


@dataclasses.dataclass(frozen=True)
class Look:
    kind: LookKind
    text: str | None = None
    orders: tuple[str, ...] = ()
    is_told: bool = False
    delay_seconds: float = 0
    refuse_as: str | None = None


@dataclasses.dataclass(frozen=True)
class AskedLook:
    kind: LookKind
    model: str
    asked: str
    picture_bytes: int | None
    headers: Mapping[str, object]


@dataclasses.dataclass(frozen=True)
class ReceivedAudio:
    seconds: float
    speech_seconds: float
    loudest_level: float


@dataclasses.dataclass(frozen=True)
class LoggedMessage:
    at: float
    message: Mapping[str, object]


@dataclasses.dataclass(frozen=True)
class CallSummary:
    id: str
    state: str
    ended_by: str | None
    audio: ReceivedAudio


@dataclasses.dataclass(frozen=True)
class VoiceCall:
    id: str
    state: str
    ended_by: str | None
    headers: Mapping[str, object]
    session: Mapping[str, object]
    audio: ReceivedAudio
    received: tuple[LoggedMessage, ...]
    sent: tuple[LoggedMessage, ...]

    def summarize(self) -> CallSummary:
        return CallSummary(self.id, self.state, self.ended_by, self.audio)


@dataclasses.dataclass(frozen=True)
class Recording:
    call_id: str
    wav: bytes


class FakeVoiceClient(Protocol):
    def health(self) -> VoiceHealth: ...

    def queue_scripts(
        self,
        scripts: tuple[Mapping[str, object], ...],
    ) -> QueueResult: ...

    def queue_look(self, look: Look) -> QueueResult: ...

    def looks(self) -> tuple[AskedLook, ...]: ...

    def set_allowance(self, allowance: Allowance) -> Allowance: ...

    def reset(self) -> ResetResult: ...

    def cue(self) -> CueResult: ...

    def calls(self) -> tuple[VoiceCall, ...]: ...

    def audio(self, call_id: str) -> bytes: ...


class VoiceController:
    def __init__(self, client: FakeVoiceClient) -> None:
        self._client = client

    def health(self) -> VoiceHealth:
        return self._client.health()

    def queue_scripts(self, scripts: tuple[Mapping[str, object], ...]) -> QueueResult:
        if not scripts:
            msg = "At least one script is required."
            raise fakes_domain.SchemaError(msg)
        return self._client.queue_scripts(scripts)

    def queue_look(self, look: Look) -> QueueResult:
        return self._client.queue_look(look)

    def looks(self) -> tuple[AskedLook, ...]:
        return self._client.looks()

    def set_allowance(self, allowance: Allowance) -> Allowance:
        return self._client.set_allowance(allowance)

    def reset(self) -> ResetResult:
        return self._client.reset()

    def cue(self) -> CueResult:
        return self._client.cue()

    def calls(self) -> tuple[CallSummary, ...]:
        return tuple(call.summarize() for call in self._client.calls())

    def call(self, call_id: str | None = None) -> VoiceCall:
        calls = self._client.calls()
        if call_id is None and calls:
            return calls[-1]
        for call in calls:
            if call.id == call_id:
                return call
        msg = (
            "The fake voice has no calls yet."
            if call_id is None
            else f"The fake voice has no call {call_id!r}."
        )
        raise UnknownCallError(msg)

    def recording(self, call_id: str | None = None) -> Recording:
        call = self.call(call_id)
        return Recording(call.id, self._client.audio(call.id))
