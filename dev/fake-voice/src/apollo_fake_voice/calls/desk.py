from __future__ import annotations

import asyncio
import collections
import dataclasses
from typing import TYPE_CHECKING, Literal, Protocol

from apollo_fake_voice.calls import conversation, events, scripts

if TYPE_CHECKING:
    from collections.abc import Iterable, Mapping

SESSION_SECONDS = 2 * 60 * 60
USAGE_WINDOW_SECONDS = 7 * 24 * 60 * 60
DEFAULT_RESET_SECONDS = 2 * 24 * 60 * 60
USED_UP_PERCENT = 100

type CallState = Literal["connecting", "active", "ended", "refused"]


class InvalidOfferError(ValueError):
    pass


class UnknownCallError(LookupError):
    pass


class NoMediaPortError(RuntimeError):
    pass


class HungUpWhileStartingError(RuntimeError):
    pass


class Clock(Protocol):
    def now_unix_seconds(self) -> int: ...

    def monotonic_seconds(self) -> float: ...


@dataclasses.dataclass(frozen=True)
class Offer:
    sdp: str
    session: Mapping[str, object]
    headers: Mapping[str, object]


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


class Call:
    def __init__(
        self,
        call_id: str,
        offer: Offer,
        script: scripts.Script,
        ids: events.IdGenerator,
        clock: Clock,
    ) -> None:
        self.id = call_id
        self.offer = offer
        self.state: CallState = "connecting"
        self.ended_by: str | None = None
        self.heard = HeardAudio()
        self.received: list[LoggedMessage] = []
        self.sent: list[LoggedMessage] = []
        self._clock = clock
        self._started_at = clock.monotonic_seconds()
        expires_at = clock.now_unix_seconds() + SESSION_SECONDS
        self.conversation = conversation.Conversation(
            script, ids, events.SessionStarted(call_id, expires_at)
        )

    def activate(self) -> None:
        self.state = "active"

    def end(self, ended_by: str) -> None:
        if self.state == "ended":
            return
        self.state = "ended"
        self.ended_by = ended_by

    def refuse(self, refused_as: str) -> None:
        self.state = "refused"
        self.ended_by = refused_as

    def log_received(self, message: Mapping[str, object]) -> None:
        self.received.append(LoggedMessage(self._seconds(), message))

    def log_sent(self, message: Mapping[str, object]) -> None:
        self.sent.append(LoggedMessage(self._seconds(), message))

    def _seconds(self) -> float:
        return round(self._clock.monotonic_seconds() - self._started_at, 2)


class Connector(Protocol):
    async def connect(self, call: Call) -> str: ...

    async def hang_up_all(self, reason: str) -> None: ...


@dataclasses.dataclass(frozen=True)
class Allowance:
    used_percent: int = 0
    resets_at: int | None = None


@dataclasses.dataclass(frozen=True)
class Usage:
    used_percent: int
    resets_at: int
    resets_in_seconds: int


@dataclasses.dataclass(frozen=True)
class Answered:
    call_id: str
    sdp: str


@dataclasses.dataclass(frozen=True)
class RefusedAsUsedUp:
    usage: Usage
    voice_limit_message: str | None


@dataclasses.dataclass(frozen=True)
class RefusedAsNotSignedIn:
    pass


type StartResult = Answered | RefusedAsUsedUp | RefusedAsNotSignedIn


class VoiceDesk:
    def __init__(
        self,
        connector: Connector,
        clock: Clock,
        ids: events.IdGenerator,
    ) -> None:
        self._connector = connector
        self._clock = clock
        self._ids = ids
        self._scripts: collections.deque[scripts.Script] = collections.deque()
        self._allowance = Allowance()
        self.calls: list[Call] = []

    def enqueue(self, queued: Iterable[scripts.Script]) -> int:
        self._scripts.extend(queued)
        return len(self._scripts)

    def set_allowance(self, allowance: Allowance) -> None:
        self._allowance = allowance

    async def reset(self) -> None:
        self._scripts.clear()
        self._allowance = Allowance()
        self.calls.clear()
        await self._connector.hang_up_all("reset")

    def cue(self) -> Call:
        for call in reversed(self.calls):
            if call.state in {"connecting", "active"}:
                call.conversation.cue()
                return call
        msg = "No call is on that could get the cue."
        raise UnknownCallError(msg)

    def find_call(self, call_id: str) -> Call:
        for call in self.calls:
            if call.id == call_id:
                return call
        msg = f"Unknown call {call_id!r}."
        raise UnknownCallError(msg)

    async def start(self, offer: Offer) -> StartResult:
        script = self._next_script()
        call = Call(self._ids.next_id("rtc_u0"), offer, script, self._ids, self._clock)
        match script.refusal:
            case scripts.UsedUp() as used_up:
                call.refuse("used_up")
                self.calls.append(call)
                spent = Allowance(USED_UP_PERCENT, used_up.resets_at)
                return RefusedAsUsedUp(self.usage(spent), used_up.voice_limit_message)
            case scripts.NotSignedIn():
                call.refuse("not_signed_in")
                self.calls.append(call)
                return RefusedAsNotSignedIn()
        answer = await self._connector.connect(call)
        self.calls.append(call)
        await asyncio.sleep(script.answers_after)
        return Answered(call.id, answer)

    def _next_script(self) -> scripts.Script:
        if self._allowance.used_percent >= USED_UP_PERCENT:
            refusal = scripts.UsedUp(self._allowance.resets_at)
            return scripts.Script(steps=(), refusal=refusal)
        return self._scripts.popleft() if self._scripts else scripts.DEFAULT_SCRIPT

    def usage(self, allowance: Allowance | None = None) -> Usage:
        allowance = allowance or self._allowance
        now = self._clock.now_unix_seconds()
        resets_at = allowance.resets_at
        if resets_at is None:
            resets_at = now + DEFAULT_RESET_SECONDS
        return Usage(allowance.used_percent, resets_at, max(0, resets_at - now))
