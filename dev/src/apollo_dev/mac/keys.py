from __future__ import annotations

import dataclasses

from apollo_dev.stack import domain as stack_domain

_MODIFIERS = ("cmd", "ctrl", "alt", "shift", "fn")

# Places on a US keyboard, as in Carbon's HIToolbox/Events.h.
_KEY_CODES = {
    **dict(zip("asdfhgzxcv", range(10), strict=True)),
    **dict(zip("bqweryt123465=97-80]ou[ip", range(11, 36), strict=True)),
    "return": 36,
    **dict(zip("lj'k;\\,/nm.", range(37, 48), strict=True)),
    "tab": 48,
    "space": 49,
    "`": 50,
    "delete": 51,
    "escape": 53,
    "home": 115,
    "pageup": 116,
    "forwarddelete": 117,
    "end": 119,
    "pagedown": 121,
    "left": 123,
    "right": 124,
    "down": 125,
    "up": 126,
    "f1": 122,
    "f2": 120,
    "f3": 99,
    "f4": 118,
    "f5": 96,
    "f6": 97,
    "f7": 98,
    "f8": 100,
    "f9": 101,
    "f10": 109,
    "f11": 103,
    "f12": 111,
}


@dataclasses.dataclass(frozen=True)
class Chord:
    key_code: int
    modifiers: tuple[str, ...]


def parse_chord(text: str) -> Chord:
    *modifiers, key = text.lower().split("+")
    unknown = [name for name in modifiers if name not in _MODIFIERS]
    if unknown:
        msg = (
            f"{unknown[0]!r} in {text!r} can't be held. Use {', '.join(_MODIFIERS)}, "
            "and then one key, such as 'shift+alt+space'."
        )
        raise stack_domain.InvalidArgumentError(msg)
    if key not in _KEY_CODES:
        names = ", ".join(name for name in _KEY_CODES if len(name) > 1)
        msg = f"There is no key {key!r} in {text!r}. Use one character or {names}."
        raise stack_domain.InvalidArgumentError(msg)
    return Chord(_KEY_CODES[key], tuple(dict.fromkeys(modifiers)))
