from __future__ import annotations

import dataclasses
import enum
from typing import TypeAlias


class TapGesture(enum.StrEnum):
    TAP = "tap"
    DOUBLE_TAP = "double_tap"
    LONG_PRESS = "long_press"


class ScrollDirection(enum.StrEnum):
    UP = "up"
    DOWN = "down"
    LEFT = "left"
    RIGHT = "right"


class AndroidKey(enum.StrEnum):
    BACK = "back"
    HOME = "home"
    RECENTS = "recents"
    ENTER = "enter"
    NOTIFICATIONS = "notifications"
    QUICK_SETTINGS = "quick_settings"


class AndroidControlError(enum.StrEnum):
    CLOSED = "closed"
    STOPPED = "stopped"
    OFF = "off"
    EXPIRED = "expired"
    FORBIDDEN = "forbidden"
    STALE = "stale"
    NOT_FOUND = "not_found"
    FAILED = "failed"
    INTERRUPTED = "interrupted"
    UNAVAILABLE = "unavailable"
    TIMED_OUT = "timed_out"
    DISCONNECTED = "disconnected"


@dataclasses.dataclass(frozen=True)
class PicturePoint:
    x: int
    y: int


@dataclasses.dataclass(frozen=True)
class OpenApp:
    app: str


@dataclasses.dataclass(frozen=True)
class OpenLink:
    link: str


@dataclasses.dataclass(frozen=True)
class TapElement:
    element: int
    gesture: TapGesture


@dataclasses.dataclass(frozen=True)
class TapPoint:
    point: PicturePoint
    gesture: TapGesture


@dataclasses.dataclass(frozen=True, kw_only=True)
class TypeText:
    text: str = dataclasses.field(repr=False)
    element: int | None
    replace: bool
    submit: bool


@dataclasses.dataclass(frozen=True)
class Scroll:
    direction: ScrollDirection
    element: int | None


@dataclasses.dataclass(frozen=True, kw_only=True)
class Swipe:
    start: PicturePoint
    end: PicturePoint
    hold: bool


@dataclasses.dataclass(frozen=True, kw_only=True)
class Pinch:
    """Without an element or a point, it is in the middle of the screen."""

    element: int | None
    point: PicturePoint | None
    scale_percent: int
    rotation: int


@dataclasses.dataclass(frozen=True)
class PressKey:
    key: AndroidKey


@dataclasses.dataclass(frozen=True)
class Perform:
    element: int
    name: str
    value: str | None = dataclasses.field(repr=False)


Action: TypeAlias = (
    OpenApp
    | OpenLink
    | TapElement
    | TapPoint
    | TypeText
    | Scroll
    | Swipe
    | Pinch
    | PressKey
    | Perform
)


@dataclasses.dataclass(frozen=True, kw_only=True)
class Report:
    app: str | None = None
    target: str | None = None
    elements: str | None = dataclasses.field(default=None, repr=False)
    error: AndroidControlError | None = None
    detail: str | None = None
