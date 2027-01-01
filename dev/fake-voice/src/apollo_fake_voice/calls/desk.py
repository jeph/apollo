from __future__ import annotations

import asyncio
import collections
import dataclasses
from typing import TYPE_CHECKING, Protocol

from apollo_fake_voice.calls import conversation, events, record, scripts

if TYPE_CHECKING:
    from collections.abc import Iterable, Mapping

SESSION_SECONDS = 2 * 60 * 60
USAGE_WINDOW_SECONDS = 7 * 24 * 60 * 60
DEFAULT_RESET_SECONDS = 2 * 24 * 60 * 60
USED_UP_PERCENT = 100


class InvalidOfferError(ValueError):
    pass


class UnknownCallError(LookupError):
    pass


class NoMediaPortError(RuntimeError):
    pass


class HungUpWhileStartingError(RuntimeError):
    pass


@dataclasses.dataclass(frozen=True)
class Offer:
    sdp: str
    session: Mapping[str, object]
    headers: Mapping[str, object]


class Call(record.CallRecord):
    def __init__(
        self,
        call_id: str,
        offer: Offer,
        script: scripts.Script,
        ids: events.IdGenerator,
        clock: record.Clock,
    ) -> None:
        super().__init__(call_id, clock)
        self.offer = offer
        expires_at = clock.now_unix_seconds() + SESSION_SECONDS
        self.conversation = conversation.Conversation(
            script, ids, events.SessionStarted(call_id, expires_at)
        )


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


class VoiceDesk:
    def __init__(
        self,
        connector: Connector,
        clock: record.Clock,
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
            if call.is_on:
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

    async def start(self, offer: Offer) -> Answered | scripts.Refusal:
        script = self._next_script()
        call = Call(self._ids.next_id("rtc_u0"), offer, script, self._ids, self._clock)
        if script.refusal is not None:
            call.refuse(script.refusal)
            self.calls.append(call)
            return script.refusal
        answer = await self._connector.connect(call)
        self.calls.append(call)
        await asyncio.sleep(script.answers_after)
        return Answered(call.id, answer)

    def _next_script(self) -> scripts.Script:
        if self._allowance.used_percent >= USED_UP_PERCENT:
            refusal = scripts.UsedUp(self._allowance.resets_at)
            return scripts.Script(steps=(), refusal=refusal)
        return self._scripts.popleft() if self._scripts else scripts.DEFAULT_SCRIPT

    def usage_of(self, used_up: scripts.UsedUp) -> Usage:
        return self.usage(Allowance(USED_UP_PERCENT, used_up.resets_at))

    def usage(self, allowance: Allowance | None = None) -> Usage:
        allowance = allowance or self._allowance
        now = self._clock.now_unix_seconds()
        resets_at = allowance.resets_at
        if resets_at is None:
            resets_at = now + DEFAULT_RESET_SECONDS
        return Usage(allowance.used_percent, resets_at, max(0, resets_at - now))
