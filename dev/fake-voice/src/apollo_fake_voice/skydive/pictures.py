from __future__ import annotations

import dataclasses
import math
from typing import Protocol

_MOST_BLOCKS = 16_384


@dataclasses.dataclass(frozen=True)
class Size:
    width: int
    height: int

    @property
    def is_too_large(self) -> bool:
        """Tell if Skydive breaks off. 2720 x 1536 worked and 2752 x 1548 didn't."""
        blocks = math.ceil(self.width / 16) * math.ceil(self.height / 16)
        return blocks > _MOST_BLOCKS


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
        self.first_image: Image | None = None
        self.latest_image: Image | None = None
        self.out_of_order = 0
        self._last_taken_ntp_ms = 0

    @property
    def wrong_size(self) -> int:
        return sum(picture.size != self.promised for picture in self.seen)

    @property
    def undated(self) -> int:
        return sum(picture.taken_ntp_ms is None for picture in self.seen)

    def taken_ntp_ms(self, seconds_ago: float) -> int | None:
        """Tell when the picture was taken that was the latest one back then."""
        times = [
            seen.taken_ntp_ms for seen in self.seen if seen.taken_ntp_ms is not None
        ]
        if not times:
            return None
        back_then = times[-1] - seconds_ago * 1_000
        return next((time for time in reversed(times) if time <= back_then), times[0])

    def has_one_from(self, at: float) -> bool:
        """Tell if one was taken at that time of the session or later."""
        dated = [
            (seen.taken_ntp_ms, seen.taken_ntp_ms - seen.at * 1_000)
            for seen in self.seen
            if seen.taken_ntp_ms is not None
        ]
        if not dated:
            return False
        latest, _ = dated[-1]
        # The picture that was on its way for the shortest time shows best how far the
        # client's clock is ahead.
        return latest >= at * 1_000 + max(ahead for _, ahead in dated)

    def add(self, picture: Picture, image: Image) -> None:
        self.seen.append(picture)
        self.first_image = self.first_image or image
        self.latest_image = image
        if picture.taken_ntp_ms is None:
            return
        if picture.taken_ntp_ms <= self._last_taken_ntp_ms:
            self.out_of_order += 1
        self._last_taken_ntp_ms = picture.taken_ntp_ms
