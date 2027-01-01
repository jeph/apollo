from __future__ import annotations

import dataclasses
from typing import TYPE_CHECKING, Literal, Protocol

from apollo_fake_voice.calls import scripts

if TYPE_CHECKING:
    from collections.abc import Mapping

type CallState = Literal["connecting", "active", "ended", "refused"]


class Clock(Protocol):
    def now_unix_seconds(self) -> int: ...

    def now_unix_ms(self) -> int: ...

    def monotonic_seconds(self) -> float: ...


@dataclasses.dataclass(frozen=True)
class LoggedMessage:
    at: float
    message: Mapping[str, object]


@dataclasses.dataclass
class HeardAudio:
    seconds: float = 0.0
    speech_seconds: float = 0.0
    loudest_level: float = 0.0
    recording: bytearray = dataclasses.field(default_factory=bytearray)


class CallRecord:
    def __init__(self, call_id: str, clock: Clock) -> None:
        self.id = call_id
        self.state: CallState = "connecting"
        self.ended_by: str | None = None
        self.heard = HeardAudio()
        self.received: list[LoggedMessage] = []
        self.sent: list[LoggedMessage] = []
        self._clock = clock
        self._started_at = clock.monotonic_seconds()

    @property
    def is_on(self) -> bool:
        return self.state in {"connecting", "active"}

    def activate(self) -> None:
        self.state = "active"

    def end(self, ended_by: str) -> None:
        if self.state == "ended":
            return
        self.state = "ended"
        self.ended_by = ended_by

    def refuse(self, refusal: scripts.Refusal) -> None:
        self.state = "refused"
        is_used_up = isinstance(refusal, scripts.UsedUp)
        self.ended_by = "used_up" if is_used_up else "not_signed_in"

    def log_received(self, message: Mapping[str, object]) -> None:
        self.received.append(LoggedMessage(self.seconds(), message))

    def log_sent(self, message: Mapping[str, object]) -> None:
        self.sent.append(LoggedMessage(self.seconds(), message))

    def seconds(self) -> float:
        return round(self._clock.monotonic_seconds() - self._started_at, 2)
