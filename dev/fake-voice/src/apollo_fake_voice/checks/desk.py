from __future__ import annotations

import collections
import dataclasses
from typing import TYPE_CHECKING, Protocol

from apollo_fake_voice.calls import desk, scripts

if TYPE_CHECKING:
    from collections.abc import Iterable, Mapping


@dataclasses.dataclass(frozen=True)
class Refused:
    message: str = "The fake voice refuses this check."


@dataclasses.dataclass(frozen=True)
class BrokenOff:
    pass


type Failure = scripts.Refusal | Refused | BrokenOff


@dataclasses.dataclass(frozen=True)
class Check:
    is_told: bool = False
    delay_seconds: float = 0
    failure: Failure | None = None


@dataclasses.dataclass(frozen=True)
class AskedCheck:
    model: str
    asked: str
    headers: Mapping[str, object]


class UsageReader(Protocol):
    def __call__(self, allowance: desk.Allowance | None = None) -> desk.Usage: ...


class Sleep(Protocol):
    async def __call__(self, delay: float, /) -> None: ...


class CheckDesk:
    def __init__(self, usage: UsageReader, sleep: Sleep) -> None:
        self._usage = usage
        self._sleep = sleep
        self._queued: collections.deque[Check] = collections.deque()
        self.asked: list[AskedCheck] = []

    def enqueue(self, checks: Iterable[Check]) -> int:
        self._queued.extend(checks)
        return len(self._queued)

    def reset(self) -> None:
        self._queued.clear()
        self.asked.clear()

    async def check(self, asked: AskedCheck) -> Check:
        self.asked.append(asked)
        usage = self._usage()
        if usage.used_percent >= desk.USED_UP_PERCENT:
            return Check(failure=scripts.UsedUp(usage.resets_at))
        check = self._queued.popleft() if self._queued else Check()
        await self._sleep(check.delay_seconds)
        return check

    def usage_of(self, used_up: scripts.UsedUp) -> desk.Usage:
        return self._usage(desk.Allowance(desk.USED_UP_PERCENT, used_up.resets_at))
