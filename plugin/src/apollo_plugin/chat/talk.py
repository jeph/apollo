from __future__ import annotations

import dataclasses
from typing import TYPE_CHECKING

from apollo_plugin.live import call_context

if TYPE_CHECKING:
    from collections.abc import Iterable, Sequence

MAX_LINES = 100


@dataclasses.dataclass(frozen=True)
class SpokenLine:
    speaker: call_context.Speaker
    text: str
    is_request: bool = False


@dataclasses.dataclass(frozen=True)
class SpokenLinesEvent:
    conversation_id: str
    message_id: int
    lines: tuple[SpokenLine, ...]


def opening(lines: Iterable[SpokenLine]) -> str:
    said = (line.text for line in lines if line.speaker is call_context.Speaker.USER)
    return next(said, "")


def newest_answer(lines: Sequence[SpokenLine]) -> str:
    """Return what the voice said last, unless Hermes was asked something since."""
    for line in reversed(lines):
        if line.is_request:
            return ""
        if line.speaker is call_context.Speaker.VOICE:
            return line.text
    return ""


def merge(
    requests: Iterable[tuple[str, tuple[SpokenLine, ...]]],
) -> tuple[SpokenLine, ...]:
    """Join the lines of several requests, of which only some were spoken."""
    merged: list[SpokenLine] = []
    has_spoken = False
    for text, lines in requests:
        has_spoken = has_spoken or bool(lines)
        merged.extend(
            lines or (SpokenLine(call_context.Speaker.USER, text, is_request=True),)
        )
    return tuple(merged) if has_spoken else ()
