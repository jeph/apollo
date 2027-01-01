from __future__ import annotations

import dataclasses
from typing import TYPE_CHECKING

from apollo_fake_voice.calls import turns

if TYPE_CHECKING:
    from collections.abc import Iterable, Iterator, Mapping, Sequence

_CONFIRM = "computer.confirm"
_TEXT = "computer.text"

type Command = Mapping[str, object]


@dataclasses.dataclass(frozen=True)
class Result:
    id: str
    status: str
    code: str | None = None
    output: str | None = None


@dataclasses.dataclass
class Task:
    """A command or tool call, with its result once the client has sent one."""

    id: str
    what: Mapping[str, object]
    result: Result | None = None

    @property
    def is_confirmation(self) -> bool:
        return self.what.get("type") == _CONFIRM


@dataclasses.dataclass(frozen=True)
class Begin:
    """`preview` is missing for text, which Skydive begins without any."""

    command_id: str
    kind: object
    picture_ntp_ms: int
    preview: Command | None


@dataclasses.dataclass(frozen=True)
class Append:
    command_id: str
    text: str


@dataclasses.dataclass(frozen=True)
class Ready:
    command_id: str
    picture_ntp_ms: int
    command: Command


type Update = Begin | Append | Ready


def whole(commands: Iterable[Task], picture_ntp_ms: int) -> Iterator[Sequence[Update]]:
    yield [Ready(task.id, picture_ntp_ms, task.what) for task in commands]


def in_pieces(
    commands: Iterable[Task], picture_ntp_ms: int
) -> Iterator[Sequence[Update]]:
    """Split as Skydive does, which starts to send a text before it knows all of it."""
    batch: list[Update] = []
    for task in commands:
        text = task.what.get("text")
        if isinstance(text, str) and text.strip():
            first, *others = turns.split_pieces(text)
            kind, first = task.what["type"], first.lstrip()
            has_preview = kind != _TEXT
            preview = {**task.what, "text": first} if has_preview else None
            pieces = others if has_preview else [first, *others]
            yield [*batch, Begin(task.id, kind, picture_ntp_ms, preview)]
            if len(pieces) > 1:
                yield [Append(task.id, piece) for piece in pieces[:-1]]
            batch = [Append(task.id, piece) for piece in pieces[-1:]]
        batch.append(Ready(task.id, picture_ntp_ms, task.what))
    yield batch
