from __future__ import annotations

import contextlib
import dataclasses
from typing import TYPE_CHECKING, Protocol

if TYPE_CHECKING:
    from collections.abc import AsyncGenerator, Awaitable, Callable

INBOX_CHAT_ID = "inbox"
ARRIVAL_BATCH_SIZE = 50


@dataclasses.dataclass(frozen=True)
class InboxCard:
    card_id: int
    title: str | None
    content: str
    created_at_ms: int
    is_read: bool = False
    conversation_id: str | None = None
    raw_content: str | None = None


class InboxStore(Protocol):
    def add(
        self,
        *,
        title: str | None,
        content: str,
        created_at_ms: int,
        raw_content: str | None = None,
    ) -> InboxCard: ...

    def get(self, card_id: int) -> InboxCard | None: ...

    def get_by_conversation(self, conversation_id: str) -> InboxCard | None: ...

    def list_cards(self, *, after_id: int, limit: int) -> tuple[InboxCard, ...]: ...

    def changes(
        self, *, after_revision: int, limit: int
    ) -> tuple[tuple[int, InboxCard], ...]: ...

    def latest_id(self) -> int: ...

    def read_through_id(self) -> int: ...

    def mark_read(self, through_id: int) -> tuple[InboxCard, ...]: ...

    def mark_replied(self, card_id: int, conversation_id: str) -> InboxCard: ...

    def unlink_conversation(self, conversation_id: str) -> InboxCard | None: ...


class InboxUnavailableError(Exception):
    pass


class CardNotFoundError(Exception):
    pass


class ReplyConflictError(Exception):
    pass


class InboxService:
    def __init__(
        self,
        *,
        store: InboxStore,
        publish: Callable[[tuple[InboxCard, ...]], Awaitable[None]],
        conversation_exists: Callable[[str], Awaitable[bool]],
        now_ms: Callable[[], int],
    ) -> None:
        self._store = store
        self._publish = publish
        self._conversation_exists = conversation_exists
        self._now_ms = now_ms
        self._last_published_id = store.latest_id()
        self._pending_cards: set[int] = set()
        self._pending_threads: set[str] = set()

    def deliver(
        self, *, title: str | None, content: str, raw_content: str | None = None
    ) -> InboxCard:
        return self._store.add(
            title=title,
            content=content,
            raw_content=raw_content,
            created_at_ms=self._now_ms(),
        )

    def for_conversation(self, conversation_id: str) -> InboxCard | None:
        return self._store.get_by_conversation(conversation_id)

    def changes(
        self, *, after_revision: int, limit: int
    ) -> tuple[tuple[int, InboxCard], ...]:
        return self._store.changes(after_revision=after_revision, limit=limit)

    async def publish_arrivals(self) -> None:
        arrivals = self._store.list_cards(
            after_id=self._last_published_id, limit=ARRIVAL_BATCH_SIZE
        )
        if arrivals:
            await self._publish(arrivals)
            self._last_published_id = arrivals[-1].card_id

    async def mark_read(self, through_id: int) -> None:
        await self._publish(self._store.mark_read(through_id))

    async def unlink_conversation(self, conversation_id: str) -> None:
        card = self._store.unlink_conversation(conversation_id)
        if card is not None:
            await self._publish((card,))

    @contextlib.asynccontextmanager
    async def reply_to(
        self,
        card_id: int,
        conversation_id: str,
    ) -> AsyncGenerator[InboxCard]:
        card = self._store.get(card_id)
        if card is None:
            msg = "Inbox card not found"
            raise CardNotFoundError(msg)
        if card.conversation_id is not None or card_id in self._pending_cards:
            msg = "Inbox card already has a reply thread"
            raise ReplyConflictError(msg)
        if (
            conversation_id in self._pending_threads
            or self._store.get_by_conversation(conversation_id) is not None
        ):
            msg = "Conversation already belongs to an Inbox card"
            raise ReplyConflictError(msg)
        self._pending_cards.add(card_id)
        self._pending_threads.add(conversation_id)
        try:
            if await self._conversation_exists(conversation_id):
                msg = "Inbox replies must start a new conversation"
                raise ReplyConflictError(msg)
            yield card
            updated = self._store.mark_replied(card_id, conversation_id)
        finally:
            self._pending_threads.remove(conversation_id)
            self._pending_cards.remove(card_id)
        await self._publish((updated,))
