from __future__ import annotations

import collections

from apollo_dev.live_scenes import domain, scenes


def test_should_give_every_scene_its_own_name() -> None:
    names = collections.Counter(
        scene.name for chapter in scenes.CHAPTERS for scene in chapter.scenes
    )

    assert [name for name, uses in names.items() if uses > 1] == []


def test_should_say_why_a_scene_is_not_played_on_the_mac() -> None:
    silent = [
        scene.name
        for chapter in scenes.CHAPTERS
        for scene in chapter.scenes
        if isinstance(scene, domain.AndroidScene)
        and not (scene.not_on_mac or chapter.not_on_mac)
    ]

    assert silent == []
