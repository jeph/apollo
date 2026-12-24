from __future__ import annotations

import dataclasses
from typing import TYPE_CHECKING, Protocol

from apollo_dev.fakes import domain as fakes_domain

if TYPE_CHECKING:
    from collections.abc import Mapping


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
class Allowance:
    used_percent: int
    resets_at: int | None = None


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

    def set_allowance(self, allowance: Allowance) -> Allowance: ...

    def reset(self) -> ResetResult: ...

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

    def set_allowance(self, allowance: Allowance) -> Allowance:
        return self._client.set_allowance(allowance)

    def reset(self) -> ResetResult:
        return self._client.reset()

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
