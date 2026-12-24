from __future__ import annotations

import collections
import dataclasses
import re
from typing import TYPE_CHECKING

from apollo_fake_voice.calls import events

if TYPE_CHECKING:
    from collections.abc import Iterable, Sequence

_PIECE = re.compile(r"\s*\S{1,12}")
_TICKS_PER_PIECE = 2
_LONG_AGO = 1_000_000


def split_pieces(text: str) -> tuple[str, ...]:
    return tuple(piece.group() for piece in _PIECE.finditer(f" {text.strip()}"))


class Speech:
    def __init__(self) -> None:
        self._pieces: collections.deque[str] = collections.deque()
        self.ticks_since_piece = _LONG_AGO

    @property
    def is_pending(self) -> bool:
        return bool(self._pieces)

    def add(self, pieces: Iterable[str]) -> None:
        self._pieces.extend(pieces)

    def stop(self) -> None:
        self._pieces.clear()
        self.ticks_since_piece = _LONG_AGO

    def advance(self) -> str | None:
        self.ticks_since_piece += 1
        if not self._pieces or self.ticks_since_piece < _TICKS_PER_PIECE:
            return None
        self.ticks_since_piece = 0
        return self._pieces.popleft()


@dataclasses.dataclass
class Turn:
    id: str
    role: events.Role
    start_ms: int
    transcript: str


@dataclasses.dataclass
class _WaitingTurn:
    role: events.Role
    since_ms: int
    transcript: str


@dataclasses.dataclass(frozen=True)
class Spoken:
    role: events.Role
    text: str


class TurnLog:
    def __init__(self, ids: events.IdGenerator) -> None:
        self._ids = ids
        self._current: Turn | None = None
        self._waiting: _WaitingTurn | None = None
        self._last_user_turn: Turn | None = None

    @property
    def open_role(self) -> events.Role | None:
        return None if self._current is None else self._current.role

    @property
    def last_user_turn(self) -> Turn:
        if self._last_user_turn is None:
            msg = "The user has not said anything yet."
            raise LookupError(msg)
        return self._last_user_turn

    @property
    def waiting_since_ms(self) -> int | None:
        return None if self._waiting is None else self._waiting.since_ms

    def advance(
        self,
        span: events.Span,
        spoken: Sequence[Spoken],
        *,
        finish: bool,
    ) -> list[events.Event]:
        emitted: list[events.Event] = [
            events.TranscriptAdded(
                self._ids.next_id("item"), piece.role, piece.text, span
            )
            for piece in spoken
        ]
        if finish and self._current is not None:
            emitted.extend(self._finish(self._current, span))
        for piece in spoken:
            emitted.extend(self._add(piece, span))
        return emitted

    def _finish(self, turn: Turn, span: events.Span) -> list[events.Event]:
        whole = events.Span(turn.start_ms, span.end_ms)
        done = events.TurnDone(turn.id, turn.role, turn.transcript, whole)
        waiting = self._waiting
        self._current = self._waiting = None
        if waiting is None:
            return [done]
        return [done, self._open(waiting.role, waiting.transcript, span)]

    def _add(self, piece: Spoken, span: events.Span) -> list[events.Event]:
        if self._current is None:
            return [self._open(piece.role, piece.text, span)]
        if self._current.role == piece.role:
            self._current.transcript += piece.text
            return [events.TurnDelta(self._current.id, piece.text, span)]
        if self._waiting is None:
            self._waiting = _WaitingTurn(piece.role, span.start_ms, "")
        self._waiting.transcript += piece.text
        return []

    def _open(
        self,
        role: events.Role,
        transcript: str,
        span: events.Span,
    ) -> events.TurnCreated:
        turn = Turn(self._ids.next_id("turn"), role, span.start_ms, transcript)
        self._current = turn
        if role == "user":
            self._last_user_turn = turn
        return events.TurnCreated(turn.id, role, transcript, span)
