from __future__ import annotations

from typing import TYPE_CHECKING

from apollo_dev.live_scenes.scenes import (
    afterwards,
    approving,
    chatting,
    ending,
    phone_control,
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
    phone_control.CHAPTER,
    afterwards.CHAPTER,
)
