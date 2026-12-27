from __future__ import annotations

import dataclasses
from typing import TYPE_CHECKING, Literal

if TYPE_CHECKING:
    import pathlib

AUDIBLE_LEVEL = 0.01
MAX_CALL_SECONDS = 420
DEFAULT_SPEAKER = "Samantha"

type Message = dict[str, object]
type Fact = tuple[str, ...]
type Talker = Literal["voice", "user"]
type NewsKind = Literal["result", "failure", "question", "approval", "unrequested"]
type Awaited = Literal[
    "hand_off",
    "quiet",
    "given",
    "telling",
    "answer",
    "settled",
    "screen_question",
    "screen_note",
    "screen_left",
]
type ScreenEvent = Literal["show", "hide", "decline", "end"]
type Signal = Literal["stop", "leave"]


@dataclasses.dataclass(frozen=True)
class Say:
    text: str
    answer: tuple[Fact, ...] = ()
    during: Talker | None = None
    never: tuple[str, ...] = ()
    do: Literal["say"] = "say"


@dataclasses.dataclass(frozen=True)
class Type:
    text: str
    do: Literal["type"] = "type"


@dataclasses.dataclass(frozen=True)
class Deliver:
    kind: NewsKind
    facts: tuple[Fact, ...]
    text: str = ""
    answers: int | None = None
    during: Talker | None = None
    do: Literal["deliver"] = "deliver"


@dataclasses.dataclass(frozen=True)
class Note:
    text: str
    do: Literal["note"] = "note"


@dataclasses.dataclass(frozen=True)
class Wait:
    seconds: float
    do: Literal["wait"] = "wait"


@dataclasses.dataclass(frozen=True)
class WaitFor:
    event: Awaited
    count: int = 1
    do: Literal["wait_for"] = "wait_for"


@dataclasses.dataclass(frozen=True)
class Screen:
    event: ScreenEvent
    picture: str | None = None
    do: Literal["screen"] = "screen"


Step = Say | Type | Deliver | Note | Wait | WaitFor | Screen


type Writer = Literal["user", "assistant"]


@dataclasses.dataclass(frozen=True)
class Written:
    writer: Writer
    text: str
    count: int = 1


@dataclasses.dataclass(frozen=True)
class Case:
    name: str
    about: str
    hand_offs: int | None
    steps: tuple[Step, ...]
    never: tuple[str, ...] = ()
    requests: int | None = None
    signals: tuple[Signal, ...] = ()
    history: tuple[Written, ...] = ()


EntryKind = Literal["event", "sent", "step", "app", "stuck", "problem"]


@dataclasses.dataclass(frozen=True)
class Entry:
    at: float
    kind: EntryKind
    data: Message


@dataclasses.dataclass(frozen=True)
class Recording:
    case: str
    entries: tuple[Entry, ...]

    @property
    def is_over(self) -> bool:
        return any(entry.data.get("type") == "session.closed" for entry in self.entries)


type Result = Literal["pass", "FAIL", "broken"]


@dataclasses.dataclass(frozen=True)
class Verdict:
    result: Result
    reasons: tuple[str, ...] = ()


@dataclasses.dataclass(frozen=True)
class Options:
    names: tuple[str, ...] = ()
    runs: int = 1
    cases_file: pathlib.Path | None = None
    instructions: pathlib.Path | None = None
    model: str | None = None
    voice: str | None = None
    speaker: str = DEFAULT_SPEAKER
    output: pathlib.Path | None = None
