from __future__ import annotations

import dataclasses
from typing import TYPE_CHECKING, Protocol

if TYPE_CHECKING:
    import pathlib
    from collections.abc import Mapping


class PicturesError(ValueError):
    pass


class ArtistError(RuntimeError):
    pass


@dataclasses.dataclass(frozen=True)
class Difference:
    """How far apart two pictures are.

    The largest difference of a colour or the opacity of any pixel is from 0 to 255.
    If one set says which pixels have shapes, whose edges every system smooths in its
    own way, then such a pixel only has to fit in with those next to it.
    """

    largest: int
    pixels: int


@dataclasses.dataclass(frozen=True)
class PictureDifference:
    picture: str
    largest: int
    pixels: int


@dataclasses.dataclass(frozen=True)
class Comparison:
    is_same: bool
    compared: int
    tolerance: int
    largest: int
    different: tuple[PictureDifference, ...]
    only_in_first: tuple[str, ...]
    only_in_second: tuple[str, ...]
    other_inputs: tuple[str, ...]


class PictureFolders(Protocol):
    def read_list(self, folder: pathlib.Path) -> Mapping[str, object]:
        """Return everything that decides what a picture shows, by its name."""
        ...

    def compare(
        self, first: pathlib.Path, second: pathlib.Path, picture: str
    ) -> Difference: ...


def compare(
    folders: PictureFolders, first: pathlib.Path, second: pathlib.Path, tolerance: int
) -> Comparison:
    one = folders.read_list(first)
    other = folders.read_list(second)
    shared = [picture for picture in one if picture in other]
    if not shared:
        msg = f"{str(first)!r} and {str(second)!r} have no picture in common."
        raise PicturesError(msg)
    differences = [
        PictureDifference(picture, found.largest, found.pixels)
        for picture in shared
        if (found := folders.compare(first, second, picture)).pixels
    ]
    largest = max((difference.largest for difference in differences), default=0)
    only_in_first = tuple(picture for picture in one if picture not in other)
    only_in_second = tuple(picture for picture in other if picture not in one)
    other_inputs = tuple(name for name in shared if one[name] != other[name])
    return Comparison(
        is_same=largest <= tolerance
        and not (only_in_first or only_in_second or other_inputs),
        compared=len(shared),
        tolerance=tolerance,
        largest=largest,
        different=tuple(
            sorted(differences, key=lambda found: (-found.largest, -found.pixels))
        ),
        only_in_first=only_in_first,
        only_in_second=only_in_second,
        other_inputs=other_inputs,
    )
