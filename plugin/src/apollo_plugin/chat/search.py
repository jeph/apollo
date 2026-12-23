from __future__ import annotations

import dataclasses
from typing import TYPE_CHECKING, Protocol

if TYPE_CHECKING:
    from apollo_plugin.chat import domain as chat_domain

MAX_MATCHES = 50
MAX_TERMS = 16


@dataclasses.dataclass(frozen=True)
class SnippetPart:
    text: str
    matched: bool = False


@dataclasses.dataclass(frozen=True)
class ConversationMatch:
    conversation_id: str
    message_id: int
    role: chat_domain.MessageRole
    timestamp_ms: int
    match_count: int
    snippet: tuple[SnippetPart, ...]


class MessageIndex(Protocol):
    async def find_conversations(
        self, terms: tuple[str, ...], *, limit: int
    ) -> tuple[ConversationMatch, ...]: ...


class SearchService:
    def __init__(self, *, index: MessageIndex) -> None:
        self._index = index

    async def search(self, query: str) -> tuple[ConversationMatch, ...]:
        terms = tuple(query.replace("\0", " ").split()[:MAX_TERMS])
        if not terms:
            return ()
        return await self._index.find_conversations(terms, limit=MAX_MATCHES)
