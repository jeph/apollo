from __future__ import annotations

import collections

from apollo_dev.live_scenes import scenes


def test_should_give_every_scene_its_own_name() -> None:
    names = collections.Counter(
        scene.name for chapter in scenes.CHAPTERS for scene in chapter.scenes
    )

    assert [name for name, uses in names.items() if uses > 1] == []
