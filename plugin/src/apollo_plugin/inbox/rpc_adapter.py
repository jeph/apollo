from __future__ import annotations

import asyncio
from typing import TYPE_CHECKING

from apollo_plugin.inbox import domain
from apollo_plugin.push import domain as push_domain
from apollo_plugin.push import service as push_service
from apollo_plugin.rpc import domain as rpc_domain
from apollo_plugin.rpc import wire_models

if TYPE_CHECKING:
    from apollo_plugin.chat.event_broadcaster import SessionEventHub


def to_rpc(card: domain.InboxCard) -> rpc_domain.InboxCard:
    return rpc_domain.InboxCard(
        card_id=card.card_id,
        title=card.title,
        content=card.content,
        created_at_ms=card.created_at_ms,
        is_read=card.is_read,
        conversation_id=card.conversation_id,
    )


class InboxEventPublisher:
    def __init__(self, hub: SessionEventHub, store: domain.InboxStore) -> None:
        self._hub = hub
        self._store = store
        self._lock = asyncio.Lock()

    async def publish(self, cards: tuple[domain.InboxCard, ...]) -> None:
        if any(card.is_read for card in cards):
            through_id = self._store.read_through_id()
            self._hub.acknowledge_read(
                domain.INBOX_CHAT_ID,
                through_id,
                individual_ids=tuple(
                    card.card_id
                    for card in cards
                    if card.is_read and card.card_id > through_id
                ),
            )
        async with self._lock:
            for card in cards:
                payload = wire_models.inbox_card_from_domain(to_rpc(card))
                payload.event_id = self._notify(card)
                await self._hub.broadcast(
                    rpc_domain.EVENT_INBOX, payload.model_dump(mode="json")
                )

    def _notify(self, card: domain.InboxCard) -> str | None:
        if card.is_read or card.conversation_id is not None:
            return None
        return self._hub.notify(
            push_service.Notice(
                domain.INBOX_CHAT_ID,
                push_domain.Kind.INBOX,
                card.content,
                title=card.title or "Inbox",
                message_id=card.card_id,
            )
        )


class InboxRpcAdapter:
    def __init__(self, inbox: domain.InboxService) -> None:
        self._inbox = inbox

    async def handle_read_inbox(
        self,
        request: rpc_domain.ReadInboxRequest,
    ) -> rpc_domain.ReadInboxResponse:
        await self._inbox.mark_read(request.through_id)
        return rpc_domain.ReadInboxResponse(through_id=request.through_id)
