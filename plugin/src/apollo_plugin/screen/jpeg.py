from __future__ import annotations

import dataclasses

_MAGIC = b"\xff\xd8\xff"
_MARKER = 0xFF
_WITHOUT_LENGTH = frozenset({0x01, *range(0xD0, 0xD9)})
_FRAME_HEADERS = frozenset(range(0xC0, 0xD0)) - {0xC4, 0xC8, 0xCC}


@dataclasses.dataclass(frozen=True)
class Size:
    width: int
    height: int


def is_jpeg(data: bytes) -> bool:
    return data.startswith(_MAGIC)


def read_size(data: bytes) -> Size | None:
    position = 0
    while position + 1 < len(data) and data[position] == _MARKER:
        marker = data[position + 1]
        if marker == _MARKER:
            position += 1
        elif marker in _WITHOUT_LENGTH:
            position += 2
        elif marker in _FRAME_HEADERS:
            return _frame_size(data[position + 5 : position + 9])
        else:
            position += 2 + int.from_bytes(data[position + 2 : position + 4], "big")
    return None


def _frame_size(field: bytes) -> Size | None:
    height = int.from_bytes(field[:2], "big")
    width = int.from_bytes(field[2:4], "big")
    return Size(width, height) if width and height else None
