"""What is left of Skydive's ink in a picture of the screen."""

from __future__ import annotations

from typing import TYPE_CHECKING

from PIL import Image, ImageChops, ImageStat

if TYPE_CHECKING:
    import pathlib

    from apollo_dev.device import domain as device_domain

type _Box = tuple[int, int, int, int]

_RED = (220, 38, 38)
_COLOR_TOLERANCE = 40
_REACH = 40


def red_thickness(picture: pathlib.Path, at: device_domain.Point) -> int:
    """Measure a red stroke that lies across."""
    square = _square(picture, at)
    return _pixels(square.crop((_REACH, 0, _REACH + 1, square.height)), _RED)


def red_pixels(picture: pathlib.Path, at: device_domain.Point) -> int:
    return _pixels(_square(picture, at), _RED)


def red_pixels_below(picture: pathlib.Path, top: int) -> int:
    with Image.open(picture) as image:
        below = image.convert("RGB").crop((0, top, image.width, image.height))
    return _pixels(below, _RED)


def changed_pixels(
    before: pathlib.Path, after: pathlib.Path, at: device_domain.Point
) -> int:
    return _changes(_square(before, at), _square(after, at))


def changed_share(before: pathlib.Path, after: pathlib.Path, area: _Box) -> float:
    """Compare one part of two pictures of the same size, from 0 to 1."""
    parts = [_crop(picture, area) for picture in (before, after)]
    return _changes(*parts) / (parts[0].width * parts[0].height)


def brightness_change(
    before: pathlib.Path, after: pathlib.Path, part: tuple[float, float, float, float]
) -> float:
    """Compare a part, in shares of the picture, of two that may differ in size."""
    means: list[list[float]] = []
    for picture in (before, after):
        with Image.open(picture) as image:
            width, height = image.size
        left, top, right, bottom = part
        area = (
            int(left * width),
            int(top * height),
            int(right * width),
            int(bottom * height),
        )
        means.append(ImageStat.Stat(_crop(picture, area)).mean)
    return max(abs(one - other) for one, other in zip(*means, strict=True))


def _square(picture: pathlib.Path, at: device_domain.Point) -> Image.Image:
    return _crop(picture, (at.x - _REACH, at.y - _REACH, at.x + _REACH, at.y + _REACH))


def _crop(picture: pathlib.Path, area: _Box) -> Image.Image:
    with Image.open(picture) as image:
        return image.convert("RGB").crop(area)


def _changes(before: Image.Image, after: Image.Image) -> int:
    change = ImageChops.difference(before, after)
    return change.width * change.height - _pixels(change, (0, 0, 0))


def _pixels(part: Image.Image, color: tuple[int, int, int]) -> int:
    """Count the pixels that are close to a color."""
    bands = ImageChops.difference(part, Image.new("RGB", part.size, color)).split()
    farthest = ImageChops.lighter(ImageChops.lighter(bands[0], bands[1]), bands[2])
    return sum(farthest.histogram()[:_COLOR_TOLERANCE])
