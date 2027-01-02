from __future__ import annotations

import io
import json
from typing import TYPE_CHECKING

import pytest
from PIL import Image

from apollo_dev.cli import app
from apollo_dev.pip import pictures_domain as domain
from apollo_dev.pip import pictures_files_adapter

if TYPE_CHECKING:
    import pathlib

    type Rgba = tuple[int, int, int, int]

_PINK = (240, 120, 200, 255)
_GREEN = (0, 255, 0, 255)


def _save_pictures(
    folder: pathlib.Path,
    pictures: dict[str, Rgba],
    *,
    hat: str = "fez",
    size: int = 4,
) -> pathlib.Path:
    folder.mkdir()
    for name, color in pictures.items():
        Image.new("RGBA", (size, size), color).save(folder / f"{name}.png")
    scene = {
        "name": "scene",
        "inputs": {"hat": hat},
        "pictures_ms": dict.fromkeys(pictures, 200),
    }
    listed = {"side": size, "diameter": 2, "step_ms": 20, "scenes": [scene]}
    (folder / "pictures.json").write_text(json.dumps(listed))
    return folder


def _change_pixel(folder: pathlib.Path, picture: str, color: Rgba) -> None:
    file = folder / f"{picture}.png"
    with Image.open(file) as image:
        image.putpixel((1, 2), color)
        image.save(file)


def _draw_stripe(file: pathlib.Path, edge: Rgba, left: int = 2) -> None:
    with Image.open(file) as image:
        image.paste(edge, (left, 0, left + 4, 9))
        image.paste(_GREEN, (left + 1, 0, left + 3, 9))
        image.save(file)


def _compare(
    first: pathlib.Path, second: pathlib.Path, tolerance: int = 0
) -> domain.Comparison:
    folders = pictures_files_adapter.LocalPictureFolders()
    return domain.compare(folders, first, second, tolerance)


class TestComparePictures:
    def test_should_find_nothing_between_equal_sets(
        self, tmp_path: pathlib.Path
    ) -> None:
        first = _save_pictures(tmp_path / "a", {"wink": _PINK, "yawn": _PINK})
        second = _save_pictures(tmp_path / "b", {"wink": _PINK, "yawn": _PINK})

        assert _compare(first, second) == domain.Comparison(
            is_same=True,
            compared=2,
            tolerance=0,
            largest=0,
            different=(),
            only_in_first=(),
            only_in_second=(),
            other_inputs=(),
        )

    def test_should_report_single_pixels_with_the_largest_difference_first(
        self, tmp_path: pathlib.Path
    ) -> None:
        pictures = {"wink": _PINK, "yawn": _PINK, "tilt": _PINK}
        first = _save_pictures(tmp_path / "a", pictures)
        second = _save_pictures(tmp_path / "b", pictures)
        _change_pixel(second, "wink", (240, 121, 200, 255))
        _change_pixel(second, "tilt", (240, 120, 193, 255))

        found = _compare(first, second)

        assert not found.is_same
        assert found.largest == 7
        assert found.different == (
            domain.PictureDifference("tilt", largest=7, pixels=1),
            domain.PictureDifference("wink", largest=1, pixels=1),
        )

    @pytest.mark.parametrize(("tolerance", "is_same"), [(6, False), (7, True)])
    def test_should_accept_differences_up_to_the_tolerance(
        self, tmp_path: pathlib.Path, tolerance: int, *, is_same: bool
    ) -> None:
        first = _save_pictures(tmp_path / "a", {"wink": _PINK})
        second = _save_pictures(tmp_path / "b", {"wink": (240, 120, 193, 255)})

        assert _compare(first, second, tolerance).is_same == is_same

    def test_should_let_only_the_edges_of_shapes_be_smoothed_in_another_way(
        self, tmp_path: pathlib.Path
    ) -> None:
        android = _save_pictures(tmp_path / "a", {"star": _PINK, "pip": _PINK}, size=9)
        mac = _save_pictures(tmp_path / "b", {"star": _PINK, "pip": _PINK}, size=9)
        for picture in ("star", "pip"):
            _draw_stripe(android / f"{picture}.png", edge=(200, 180, 150, 255))
            _draw_stripe(mac / f"{picture}.png", edge=(120, 200, 80, 255))
        (mac / "shaders").mkdir()
        Image.new("RGBA", (9, 9), _PINK).save(mac / "shaders/star.png")

        found = _compare(android, mac)

        assert [different.picture for different in found.different] == ["pip"]

    def test_should_notice_a_shape_in_another_place(
        self, tmp_path: pathlib.Path
    ) -> None:
        android = _save_pictures(tmp_path / "a", {"star": _PINK}, size=9)
        mac = _save_pictures(tmp_path / "b", {"star": _PINK}, size=9)
        _draw_stripe(android / "star.png", edge=_GREEN, left=1)
        _draw_stripe(mac / "star.png", edge=_GREEN, left=4)
        (mac / "shaders").mkdir()
        Image.new("RGBA", (9, 9), _PINK).save(mac / "shaders/star.png")

        assert _compare(android, mac).largest == 240

    def test_should_see_opacity_but_not_the_colour_of_clear_pixels(
        self, tmp_path: pathlib.Path
    ) -> None:
        first = _save_pictures(
            tmp_path / "a", {"clear": (0, 0, 0, 0), "glow": (0, 0, 0, 9)}
        )
        second = _save_pictures(
            tmp_path / "b", {"clear": (255, 255, 255, 0), "glow": (0, 0, 0, 12)}
        )

        assert _compare(first, second).different == (
            domain.PictureDifference("glow", largest=3, pixels=16),
        )

    def test_should_never_call_sets_the_same_that_show_other_things(
        self, tmp_path: pathlib.Path
    ) -> None:
        first = _save_pictures(tmp_path / "a", {"wink": _PINK, "old": _PINK})
        second = _save_pictures(
            tmp_path / "b", {"wink": _PINK, "new": _PINK}, hat="crown"
        )

        assert _compare(first, second, tolerance=255) == domain.Comparison(
            is_same=False,
            compared=1,
            tolerance=255,
            largest=0,
            different=(),
            only_in_first=("old",),
            only_in_second=("new",),
            other_inputs=("wink",),
        )

    def test_should_refuse_what_it_cannot_compare(self, tmp_path: pathlib.Path) -> None:
        first = _save_pictures(tmp_path / "a", {"wink": _PINK})
        larger = _save_pictures(tmp_path / "b", {"wink": _PINK}, size=5)
        incomplete = _save_pictures(tmp_path / "c", {"wink": _PINK})
        (incomplete / "wink.png").unlink()
        unrelated = _save_pictures(tmp_path / "d", {"yawn": _PINK})
        empty = tmp_path / "e"

        for second, reason in (
            (larger, "pixels in one set"),
            (incomplete, "Can't read the picture"),
            (unrelated, "no picture in common"),
            (empty, "no readable pictures.json"),
        ):
            with pytest.raises(domain.PicturesError, match=reason):
                _compare(first, second)

    def test_should_fail_the_command_only_if_the_sets_differ(
        self, tmp_path: pathlib.Path
    ) -> None:
        first = _save_pictures(tmp_path / "a", {"wink": _PINK})
        same = _save_pictures(tmp_path / "b", {"wink": _PINK})
        other = _save_pictures(tmp_path / "c", {"wink": (0, 0, 0, 255)})

        codes = [
            app.run_cli(
                ["pip", "compare", str(first), str(second)], stdout=io.StringIO()
            )
            for second in (same, other)
        ]

        assert codes == [0, 1]
