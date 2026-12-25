from __future__ import annotations

import re
from xml.parsers import expat

from apollo_dev.device import domain

_BOUNDS = re.compile(r"\[(-?\d+),(-?\d+)\]\[(-?\d+),(-?\d+)\]")
_LABEL_ATTRIBUTES = ("text", "content-desc", "hint")
_START = b"<?xml"
_END = b"</hierarchy>"
_IS_WHOLE_DOCUMENT = True


def parse(dump: bytes) -> tuple[domain.Element, ...]:
    start, end = dump.find(_START), dump.rfind(_END)
    if start < 0 or end < 0:
        reason = dump.decode(errors="replace").strip() or "it returned nothing"
        msg = f"uiautomator could not read the screen: {reason}"
        raise domain.ScreenUnreadableError(msg)

    elements: list[domain.Element] = []

    def add_node(_: str, attributes: dict[str, str]) -> None:
        labels = tuple(
            dict.fromkeys(
                attributes[name]
                for name in _LABEL_ATTRIBUTES
                if attributes.get(name, "")
            )
        )
        bounds = _BOUNDS.fullmatch(attributes.get("bounds", ""))
        if not labels or bounds is None or attributes.get("enabled") == "false":
            return
        left, top, right, bottom = map(int, bounds.groups())
        if right <= left or bottom <= top:
            return
        center = domain.Point((left + right) // 2, (top + bottom) // 2)
        elements.append(domain.Element(labels, center))

    parser = expat.ParserCreate()
    parser.StartElementHandler = add_node
    try:
        parser.Parse(dump[start : end + len(_END)], _IS_WHOLE_DOCUMENT)
    except expat.ExpatError as error:
        msg = f"uiautomator returned a broken screen: {error}"
        raise domain.ScreenUnreadableError(msg) from error
    return tuple(elements)
