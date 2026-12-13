from __future__ import annotations

from apollo_plugin.chat import conversations


class MemoryReadStore:
    def __init__(self) -> None:
        self._reads: dict[str, int] = {}

    def list_reads(self) -> dict[str, int]:
        return self._reads.copy()

    def advance(
        self, conversation_id: str, through_id: int
    ) -> conversations.ConversationRead:
        previous = self._reads.get(conversation_id, 0)
        current = max(previous, through_id)
        self._reads[conversation_id] = current
        return conversations.ConversationRead(
            conversation_id, current, advanced=current > previous
        )

    def delete(self, conversation_id: str) -> None:
        self._reads.pop(conversation_id, None)
