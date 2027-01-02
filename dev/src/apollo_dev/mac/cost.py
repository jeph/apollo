from __future__ import annotations

import dataclasses
import enum
import struct
from typing import TYPE_CHECKING

if TYPE_CHECKING:
    from collections.abc import Mapping

DEFAULT_SECONDS = 30
MIN_SECONDS = 10
MAX_SECONDS = 60
STARTING_SECONDS = 15.0
SETTLING_SECONDS = 10.0
# Apollo opens in Live for these, so its shortcut starts a call.
START_CALL = "shift+alt+space"
_MINUTE = 60
_HEADER = 8
_LONG_HEADER = 16
_LONG_SIZE = 1
_PATH_TO_SIZES = (b"moov", b"trak", b"mdia", b"minf", b"stbl", b"stsz")

type Setting = bool | int | str


class Situation(enum.StrEnum):
    OFF = "off"
    REST = "rest"
    ASLEEP = "asleep"
    CALL = "call"


_NEVER = -1
_AT_ONCE = 0
_AWAKE: Mapping[str, Setting] = {
    "apollo.assistant.on": True,
    "apollo.live.opens_in_live": False,
    "always": True,
    "dismissed": False,
    "pip.hat": "santa",
    "pip.awake": _NEVER,
    "pip.sleepy": _AT_ONCE,
}
SETTINGS: Mapping[Situation, Mapping[str, Setting]] = {
    Situation.OFF: {"apollo.assistant.on": False},
    Situation.REST: _AWAKE,
    Situation.ASLEEP: {**_AWAKE, "pip.awake": _AT_ONCE},
    Situation.CALL: {
        **_AWAKE,
        "apollo.live.opens_in_live": True,
        "apollo.live.introduced": True,
        "apollo.live.quiet_minutes": _NEVER,
    },
}


@dataclasses.dataclass(frozen=True)
class Options:
    seconds: int = DEFAULT_SECONDS
    situations: tuple[Situation, ...] = tuple(Situation)


class VideoError(ValueError):
    pass


@dataclasses.dataclass(frozen=True)
class Usage:
    """Memory is what Activity Monitor shows. What keeps the Mac awake is by name."""

    processor_ms_per_minute: float
    window_server_ms_per_minute: float
    wake_ups_per_minute: float
    memory_mb: float
    keeps_awake: tuple[str, ...]
    uses_sound: bool


@dataclasses.dataclass(frozen=True)
class Cost:
    """The clock in the menu bar alone changes the screen 60 times a minute."""

    usage: Usage
    screen_changes_per_minute: float


def screen_changes_per_minute(video: bytes, seconds: int) -> float:
    """Count a recording's pictures. macOS only adds one when the screen changed."""
    box = video
    for name in _PATH_TO_SIZES:
        box = _box(box, name)
    _, _, pictures = struct.unpack_from(">3I", box)
    return pictures * _MINUTE / seconds


def _box(inside: bytes, wanted: bytes) -> bytes:
    at = 0
    while at + _HEADER <= len(inside):
        size, name = struct.unpack_from(">I4s", inside, at)
        header = _HEADER
        if size == _LONG_SIZE:
            (size,) = struct.unpack_from(">Q", inside, at + _HEADER)
            header = _LONG_HEADER
        end = at + size if size else len(inside)
        if name == wanted:
            return inside[at + header : end]
        if end <= at:
            break
        at = end
    msg = f"The recording has no {wanted.decode()!r}."
    raise VideoError(msg)
