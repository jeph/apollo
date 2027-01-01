from __future__ import annotations

import dataclasses
from typing import TYPE_CHECKING

if TYPE_CHECKING:
    from collections.abc import Mapping

    from apollo_fake_voice.calls import scripts

DEFAULT_END_REASON = "expired"
DEFAULT_PICTURE_AFTER = 0.2


@dataclasses.dataclass(frozen=True)
class WaitForPicture:
    """For one that was taken `after` seconds from now or later.

    The client ignores a click on a picture from before the last movement, and the
    screen can move a little longer than it takes to report the result.
    """

    after: float = DEFAULT_PICTURE_AFTER


@dataclasses.dataclass(frozen=True)
class WaitForInput:
    """For a text from the client, such as what the user typed or Hermes answered."""


@dataclasses.dataclass(frozen=True)
class WaitForResults:
    """For the result of every command and tool call so far."""


@dataclasses.dataclass(frozen=True)
class WaitForCue:
    pass


@dataclasses.dataclass(frozen=True)
class Wait:
    seconds: float


@dataclasses.dataclass(frozen=True)
class Decision:
    """What Skydive decides on now but may say later, when other things overtake it."""

    seen_ago: float | None = 0.0
    """Age of the picture it decides on. None if it doesn't name one."""

    delay: float = 0.0


@dataclasses.dataclass(frozen=True)
class Order(Decision):
    commands: tuple[Mapping[str, object], ...] = ()
    in_pieces: bool = False


@dataclasses.dataclass(frozen=True)
class CallTool(Decision):
    name: str = ""
    arguments: Mapping[str, object] = dataclasses.field(default_factory=dict)


@dataclasses.dataclass(frozen=True)
class Send:
    """Any other event, sent as it is."""

    message: Mapping[str, object]


@dataclasses.dataclass(frozen=True)
class End:
    reason: str = DEFAULT_END_REASON


@dataclasses.dataclass(frozen=True)
class Drop:
    pass


type Pause = WaitForPicture | WaitForInput | WaitForResults | WaitForCue | Wait
type Step = Pause | Order | CallTool | Send | End | Drop


@dataclasses.dataclass(frozen=True)
class Script:
    steps: tuple[Step, ...] = ()
    refusal: scripts.Refusal | None = None


DEFAULT_SCRIPT = Script()
