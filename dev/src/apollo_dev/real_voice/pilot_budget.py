from __future__ import annotations

import dataclasses
from typing import TYPE_CHECKING, Protocol

if TYPE_CHECKING:
    from collections.abc import Callable


class PilotRefusedError(RuntimeError):
    pass


@dataclasses.dataclass(frozen=True)
class PilotBudget:
    sessions: int = 10
    minutes: int = 15
    seconds_each: int = 120


@dataclasses.dataclass(frozen=True)
class PilotSession:
    """It counts with all of `seconds`, because nobody tells when it really ended."""

    started_at: int
    seconds: int
    used_percent_before: int
    used_percent_after: int | None = None


type PilotSessions = tuple[PilotSession, ...]


class PilotLedger(Protocol):
    def change(self, change: Callable[[PilotSessions], PilotSessions]) -> None:
        """Keep others from reading or changing it meanwhile."""


@dataclasses.dataclass(frozen=True)
class Spent:
    sessions: int
    seconds: int

    @property
    def minutes(self) -> str:
        return f"{self.seconds / 60:.1f}".removesuffix(".0")


def spend(budget: PilotBudget, earlier: PilotSessions, session: PilotSession) -> Spent:
    for other in earlier:
        left = other.started_at + other.seconds - session.started_at
        if left > 0:
            msg = f"Another Pilot session may still be running for {left} s."
            raise PilotRefusedError(msg)
    spent = Spent(
        sessions=len(earlier) + 1,
        seconds=sum(other.seconds for other in earlier) + session.seconds,
    )
    if spent.sessions > budget.sessions:
        msg = f"All {budget.sessions} Pilot sessions of the budget are used."
        raise PilotRefusedError(msg)
    if spent.seconds > budget.minutes * 60:
        before = Spent(len(earlier), spent.seconds - session.seconds)
        msg = (
            f"Another {session.seconds} s don't fit into the budget for Pilot: "
            f"{before.minutes} of {budget.minutes} minutes are used."
        )
        raise PilotRefusedError(msg)
    return spent
