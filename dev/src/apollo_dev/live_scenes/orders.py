"""What the fake Skydive is told to do in a scene."""

from __future__ import annotations

from typing import TYPE_CHECKING

if TYPE_CHECKING:
    from collections.abc import Mapping

type Step = Mapping[str, object]
type Command = Mapping[str, object]

CUE: Step = {"do": "wait_for_cue"}
DROP: Step = {"do": "drop"}
RESULTS: Step = {"do": "wait_for_results"}
PICTURE: Step = {"do": "wait_for_picture"}
FIRST_PICTURE: Step = {"do": "wait_for_picture", "after": 0}

CLICK: Command = {"type": "computer.click", "button": "left"}
MIDDLE_CLICK: Command = {"type": "computer.click", "button": "middle"}
RIGHT_CLICK: Command = {"type": "computer.click", "button": "right"}
GRAB: Command = {"type": "computer.drag", "button": "left"}
RELEASE: Command = {"type": "computer.release"}
CANCEL_CONFIRM: Command = {"type": "computer.confirm.cancel"}
CLEAR_INK: Command = {"type": "computer.annotations.clear"}
HANG_UP: Command = {"type": "computer.hangup"}

type Spot = tuple[int, int]


def order(*commands: Command, **more: object) -> Step:
    return {"do": "order", "commands": commands, **more}


def calls(name: str, /, **arguments: str) -> Step:
    return {"do": "call_tool", "name": name, "arguments": arguments}


def move(spot: Spot) -> Command:
    x, y = spot
    return {"type": "computer.move", "x": {"absolute": x}, "y": {"absolute": y}}


def scroll(dy: int = 0, *, dx: int = 0) -> Command:
    return {"type": "computer.scroll", "dx": dx, "dy": dy}


def sleep(milliseconds: int) -> Command:
    return {"type": "computer.sleep", "ms": float(milliseconds)}


def text(words: str) -> Command:
    return {"type": "computer.text", "text": words}


def press(key: str) -> Command:
    return {"type": "computer.press", "key": key}


def hold(key: str) -> Command:
    return {"type": "computer.hold", "key": key}


def letter(character: str) -> Command:
    return {"type": "computer.press", "character": character}


def confirm(spot: Spot, seconds: int, action: str) -> Command:
    at = [float(part) for part in spot]
    ms = seconds * 1000.0
    return {"type": "computer.confirm", "at": at, "ms": ms, "action": action}


def stroke(*spots: Spot, color: str, size: int) -> Command:
    return {
        "type": "computer.ink",
        "tool": "pen",
        "points": [f"{x},{y}" for x, y in spots],
        "color": color,
        "size": size,
    }


def note(spot: Spot, words: str) -> Command:
    x, y = spot
    return {
        "type": "computer.ink",
        "tool": "text1",
        "points": [f"{x},{y}"],
        "text": words,
    }
