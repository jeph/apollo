from __future__ import annotations

import dataclasses
from typing import Protocol


@dataclasses.dataclass(frozen=True)
class Size:
    width: int
    height: int


@dataclasses.dataclass(frozen=True)
class Picture:
    at: float
    size: Size
    arrived_ntp_ms: int
    taken_ntp_ms: int | None


class Image(Protocol):
    def to_png(self) -> bytes: ...


class Pictures:
    def __init__(self, promised: Size) -> None:
        self.promised = promised
        self.seen: list[Picture] = []
        self.latest_image: Image | None = None
        self.out_of_order = 0
        self._last_taken_ntp_ms = 0

    @property
    def wrong_size(self) -> int:
        return sum(picture.size != self.promised for picture in self.seen)

    @property
    def undated(self) -> int:
        return sum(picture.taken_ntp_ms is None for picture in self.seen)

    def add(self, picture: Picture, image: Image) -> None:
        self.seen.append(picture)
        self.latest_image = image
        if picture.taken_ntp_ms is None:
            return
        if picture.taken_ntp_ms <= self._last_taken_ntp_ms:
            self.out_of_order += 1
        self._last_taken_ntp_ms = picture.taken_ntp_ms
