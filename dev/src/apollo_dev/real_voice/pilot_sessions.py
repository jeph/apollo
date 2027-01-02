from __future__ import annotations

import dataclasses
from typing import TYPE_CHECKING, Protocol

if TYPE_CHECKING:
    from collections.abc import Callable


class PilotRefusedError(RuntimeError):
    pass


@dataclasses.dataclass(frozen=True)
class PilotSession:
    """It may run for all of `seconds`, unless someone has seen it end."""

    started_at: int
    seconds: int
    used_percent_before: int
    used_percent_after: int | None = None


type PilotSessions = tuple[PilotSession, ...]


class PilotLedger(Protocol):
    def change(self, change: Callable[[PilotSessions], PilotSessions]) -> None:
        """Keep others from reading or changing it meanwhile."""


def add(earlier: PilotSessions, session: PilotSession) -> PilotSessions:
    for other in earlier:
        left = other.started_at + other.seconds - session.started_at
        if left > 0:
            msg = f"Another Pilot session may still be running for {left} s."
            raise PilotRefusedError(msg)
    return (*earlier, session)
