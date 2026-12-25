from __future__ import annotations

import collections
import dataclasses
import enum
from typing import TYPE_CHECKING, Protocol

from apollo_fake_voice.calls import desk, scripts

if TYPE_CHECKING:
    from collections.abc import Mapping

DEFAULT_TEXT = "The fake voice can't see, but the picture arrived."


class Kind(enum.Enum):
    NOTE = "note"
    QUESTION = "question"
    TELLING = "telling"


@dataclasses.dataclass(frozen=True)
class Refused:
    message: str = "The fake voice refuses this look."


@dataclasses.dataclass(frozen=True)
class BrokenOff:
    pass


type Failure = scripts.Refusal | Refused | BrokenOff


@dataclasses.dataclass(frozen=True)
class Look:
    kind: Kind
    text: str | None = None
    orders: tuple[str, ...] = ()
    is_told: bool = False
    delay_seconds: float = 0
    failure: Failure | None = None


@dataclasses.dataclass(frozen=True)
class AskedLook:
    kind: Kind
    model: str
    asked: str
    picture_bytes: int | None
    headers: Mapping[str, object]


class UsageReader(Protocol):
    def __call__(self, allowance: desk.Allowance | None = None) -> desk.Usage: ...


class Sleep(Protocol):
    async def __call__(self, delay: float, /) -> None: ...


class LookDesk:
    def __init__(self, usage: UsageReader, sleep: Sleep) -> None:
        self._usage = usage
        self._sleep = sleep
        self._queued: dict[Kind, collections.deque[Look]] = {
            kind: collections.deque() for kind in Kind
        }
        self.asked: list[AskedLook] = []

    def enqueue(self, looks: tuple[Look, ...]) -> int:
        for look in looks:
            self._queued[look.kind].append(look)
        return sum(map(len, self._queued.values()))

    def reset(self) -> None:
        for queued in self._queued.values():
            queued.clear()
        self.asked.clear()

    async def look(self, asked: AskedLook) -> Look:
        self.asked.append(asked)
        usage = self._usage()
        if usage.used_percent >= desk.USED_UP_PERCENT:
            return Look(asked.kind, failure=scripts.UsedUp(usage.resets_at))
        queued = self._queued[asked.kind]
        look = queued.popleft() if queued else Look(asked.kind, DEFAULT_TEXT)
        await self._sleep(look.delay_seconds)
        return look

    def usage_of(self, used_up: scripts.UsedUp) -> desk.Usage:
        return self._usage(desk.Allowance(desk.USED_UP_PERCENT, used_up.resets_at))
