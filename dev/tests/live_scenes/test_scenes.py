from __future__ import annotations

import collections

from apollo_dev.live_scenes import cockpit, domain, scenes


def test_should_reject_a_straight_drag_that_reaches_the_end_of_a_zigzag() -> None:
    turns = [(50, 120), (100, 100), (150, 120), (200, 100)]
    straight = [(50, 100), (100, 100), (150, 100), (200, 100), (250, 100)]

    assert not cockpit.follows_zigzag(straight, turns)


def test_should_recognize_a_zigzag_when_the_browser_combines_moves() -> None:
    turns = [(50, 120), (100, 100), (150, 120), (200, 100)]
    combined = [(48, 118), (75, 110), (151, 120), (200, 100), (250, 100)]

    assert cockpit.follows_zigzag(combined, turns)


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
