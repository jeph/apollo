from __future__ import annotations

from typing import TYPE_CHECKING

import pydantic
from PIL import Image, ImageChops, ImageFilter

from apollo_dev.pip import pictures_domain as domain

if TYPE_CHECKING:
    import pathlib
    from collections.abc import Mapping

LIST_FILE = "pictures.json"

# The same pictures without their shapes, for those that have any.
_SHADERS_FOLDER = "shaders"
_NEIGHBOURS = 3


class _SceneDto(pydantic.BaseModel):
    inputs: dict[str, pydantic.JsonValue]
    pictures_ms: dict[str, int]


class _ListDto(pydantic.BaseModel):
    side: int
    diameter: float
    step_ms: int
    scenes: list[_SceneDto]


class LocalPictureFolders:
    def read_list(self, folder: pathlib.Path) -> Mapping[str, object]:
        file = folder / LIST_FILE
        try:
            listed = _ListDto.model_validate_json(file.read_bytes())
        except (OSError, pydantic.ValidationError) as error:
            msg = f"{str(folder)!r} has no readable {LIST_FILE}: {error}"
            raise domain.PicturesError(msg) from error
        shared = listed.model_dump(exclude={"scenes"})
        return {
            picture: {**shared, **scene.inputs, "at_ms": millis}
            for scene in listed.scenes
            for picture, millis in scene.pictures_ms.items()
        }

    def compare(
        self, first: pathlib.Path, second: pathlib.Path, picture: str
    ) -> domain.Difference:
        one = _open(first / f"{picture}.png")
        other = _open(second / f"{picture}.png")
        if one.size != other.size:
            msg = (
                f"{picture!r} has {one.size} pixels in one set "
                f"and {other.size} in the other."
            )
            raise domain.PicturesError(msg)
        farthest = _farthest(ImageChops.difference(one, other))
        for folder, whole in ((first, one), (second, other)):
            shaders = folder / _SHADERS_FOLDER / f"{picture}.png"
            if shaders.exists():
                shapes = _shapes(whole, _open(shaders))
                farthest.paste(_misfit(one, other), mask=shapes)
        counts = farthest.histogram()
        largest = max(step for step, count in enumerate(counts) if count)
        return domain.Difference(largest, pixels=sum(counts[1:]))


def _farthest(difference: Image.Image) -> Image.Image:
    farthest, *channels = difference.split()
    for channel in channels:
        farthest = ImageChops.lighter(farthest, channel)
    return farthest


def _shapes(whole: Image.Image, shaders: Image.Image) -> Image.Image:
    drawn = _farthest(ImageChops.difference(whole, shaders))
    return drawn.point(lambda step: 255 if step else 0).filter(
        ImageFilter.MaxFilter(_NEIGHBOURS)
    )


def _misfit(one: Image.Image, other: Image.Image) -> Image.Image:
    return ImageChops.darker(
        _farthest(_beyond_neighbours(one, other)),
        _farthest(_beyond_neighbours(other, one)),
    )


def _beyond_neighbours(picture: Image.Image, among: Image.Image) -> Image.Image:
    """How far each pixel is from all the values around its place in the other one."""
    lowest = among.filter(ImageFilter.MinFilter(_NEIGHBOURS))
    highest = among.filter(ImageFilter.MaxFilter(_NEIGHBOURS))
    return ImageChops.lighter(
        ImageChops.subtract(lowest, picture), ImageChops.subtract(picture, highest)
    )


def _open(file: pathlib.Path) -> Image.Image:
    """Colours count as much as one can see of them, so those of clear pixels don't."""
    try:
        with Image.open(file) as image:
            premultiplied = image.convert("RGBA").convert("RGBa")
    except OSError as error:
        msg = f"Can't read the picture {str(file)!r}: {error}"
        raise domain.PicturesError(msg) from error
    return Image.merge("RGBA", premultiplied.split())
