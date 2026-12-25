from __future__ import annotations

from apollo_plugin.live import chatgpt_looks
from apollo_plugin.live import domain as live_domain

from apollo_dev.voice_cases import start_adapter


class PluginLooks:
    def __init__(self, url: str) -> None:
        self._looks = chatgpt_looks.ChatGptLooks(
            notes=start_adapter.fast_model_at(
                url, timeout_seconds=chatgpt_looks.NOTE_TIMEOUT_SECONDS
            ),
            answers=start_adapter.fast_model_at(
                url, timeout_seconds=chatgpt_looks.ANSWER_TIMEOUT_SECONDS
            ),
        )

    async def look(self, question: str | None, jpeg: bytes) -> str | None:
        if question is None:
            return await self._looks.describe(
                jpeg, agent_name=live_domain.DEFAULT_AGENT_NAME
            )
        return await self._looks.answer(
            question, jpeg, agent_name=live_domain.DEFAULT_AGENT_NAME
        )
