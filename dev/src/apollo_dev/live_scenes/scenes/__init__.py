from __future__ import annotations

from typing import TYPE_CHECKING

from apollo_dev.live_scenes.scenes import (
    afterwards,
    android_control,
    approving,
    chatting,
    ending,
    piloting,
    resting,
    starting,
    talking,
    visiting,
)

if TYPE_CHECKING:
    from apollo_dev.live_scenes import domain

CHAPTERS: tuple[domain.Chapter, ...] = (
    starting.CHAPTER,
    talking.CHAPTER,
    chatting.CHAPTER,
    approving.CHAPTER,
    ending.CHAPTER,
    visiting.CHAPTER,
    resting.CHAPTER,
    android_control.CHAPTER,
    piloting.CHAPTER,
    afterwards.CHAPTER,
)
