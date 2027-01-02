from __future__ import annotations

from typing import TYPE_CHECKING

from PIL import Image

from apollo_dev.live_scenes import ink_pictures

if TYPE_CHECKING:
    import pathlib


def test_should_say_how_much_of_a_part_has_changed(tmp_path: pathlib.Path) -> None:
    before, after = tmp_path / "before.png", tmp_path / "after.png"
    image = Image.new("RGB", (100, 100), "white")
    image.save(before)
    image.paste("black", (0, 0, 50, 25))
    image.save(after)

    shares = [
        ink_pictures.changed_share(before, after, area)
        for area in ((0, 0, 50, 50), (50, 50, 100, 100))
    ]

    assert shares == [0.5, 0.0]
