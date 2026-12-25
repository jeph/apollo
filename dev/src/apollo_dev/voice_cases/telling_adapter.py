from __future__ import annotations

import time
from typing import TYPE_CHECKING, Literal

import pydantic
from apollo_plugin.live import call_context, chatgpt_judge, fast_model
from apollo_plugin.live import domain as live_domain

from apollo_dev.voice_cases import start_adapter

if TYPE_CHECKING:
    from apollo_dev.voice_cases import domain


class _LineDto(pydantic.BaseModel):
    speaker: Literal["user", "voice"]
    text: str
    is_cut_off: bool


class _TellingDto(pydantic.BaseModel):
    text: str
    is_summary: bool
    said: tuple[_LineDto, ...]


class PluginJudge:
    def __init__(self, url: str) -> None:
        self._judge = chatgpt_judge.ChatGptJudge(
            fast_model.FastModel(
                start_adapter.plugin_exchange(url),
                model=lambda: fast_model.DEFAULT_MODEL,
                now_ms=lambda: int(time.time() * 1000),
                timeout_seconds=chatgpt_judge.JUDGE_TIMEOUT_SECONDS,
            ),
            monotonic_seconds=time.monotonic,
        )

    async def was_told(self, telling: domain.Message) -> bool | None:
        dto = _TellingDto.model_validate(telling)
        said = tuple(
            live_domain.SaidLine(
                call_context.Speaker(line.speaker), line.text, line.is_cut_off
            )
            for line in dto.said
        )
        try:
            return await self._judge.was_told(
                live_domain.Telling(dto.text, said, dto.is_summary)
            )
        except live_domain.LiveError:
            return None
