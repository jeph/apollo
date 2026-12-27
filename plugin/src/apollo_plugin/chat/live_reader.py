from __future__ import annotations

from typing import TYPE_CHECKING

from apollo_plugin.chat import domain as chat_domain
from apollo_plugin.live import call_context, earlier_chat

if TYPE_CHECKING:
    from collections.abc import Iterator

    from apollo_plugin.chat import history

_WRITERS = {
    chat_domain.MessageRole.USER: earlier_chat.Writer.USER,
    chat_domain.MessageRole.ASSISTANT: earlier_chat.Writer.ASSISTANT,
}
_SPEAKERS = {
    call_context.Speaker.USER: earlier_chat.Writer.USER,
    call_context.Speaker.VOICE: earlier_chat.Writer.ASSISTANT,
}


class HistoryChatReader:
    def __init__(self, store: history.HistoryStore) -> None:
        self._store = store

    async def read_latest(self, conversation_id: str) -> earlier_chat.EarlierChat:
        limit = earlier_chat.MAX_LINES
        messages = await self._store.read_conversation_history(
            conversation_id, limit=limit + 1
        )
        if messages is None:
            return earlier_chat.NO_CHAT
        lines = [line for message in messages[-limit:] for line in _lines(message)]
        return earlier_chat.newest(lines, is_complete=len(messages) <= limit)


def _lines(message: history.HistoryMessage) -> Iterator[earlier_chat.Line]:
    files = "".join(f"\n[File: {file.name}]" for file in message.attachments)
    if not any(line.is_request for line in message.spoken_lines):
        yield earlier_chat.Line(
            _WRITERS[message.role], f"{message.content}{files}".strip()
        )
        files = ""
    for line in message.spoken_lines:
        yield earlier_chat.Line(_SPEAKERS[line.speaker], line.text)
    if files:
        yield earlier_chat.Line(_WRITERS[message.role], files.strip())
