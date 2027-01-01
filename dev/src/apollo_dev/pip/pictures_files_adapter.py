from __future__ import annotations

from typing import TYPE_CHECKING

import pydantic
from PIL import Image, ImageChops

from apollo_dev.pip import pictures_domain as domain

if TYPE_CHECKING:
    import pathlib
    from collections.abc import Mapping

LIST_FILE = "pictures.json"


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
        channels = ImageChops.difference(one, other).split()
        farthest = channels[0]
        for channel in channels[1:]:
            farthest = ImageChops.lighter(farthest, channel)
        counts = farthest.histogram()
        largest = max(step for step, count in enumerate(counts) if count)
        return domain.Difference(largest, pixels=sum(counts[1:]))


def _open(file: pathlib.Path) -> Image.Image:
    """Colours count as much as one can see of them, so those of clear pixels don't."""
    try:
        with Image.open(file) as image:
            premultiplied = image.convert("RGBA").convert("RGBa")
    except OSError as error:
        msg = f"Can't read the picture {str(file)!r}: {error}"
        raise domain.PicturesError(msg) from error
    return Image.merge("RGBA", premultiplied.split())
