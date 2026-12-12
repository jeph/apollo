from __future__ import annotations

import asyncio
from typing import TYPE_CHECKING

from apollo_plugin.rpc import domain as rpc_domain
from apollo_plugin.rpc import wire_models

if TYPE_CHECKING:
    from apollo_plugin.chat.event_broadcaster import SessionEventHub
    from apollo_plugin.inbox import domain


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
    def __init__(self, hub: SessionEventHub) -> None:
        self._hub = hub
        self._lock = asyncio.Lock()

    async def publish(self, cards: tuple[domain.InboxCard, ...]) -> None:
        async with self._lock:
            for card in cards:
                payload = wire_models.inbox_card_from_domain(to_rpc(card))
                await self._hub.broadcast(
                    rpc_domain.EVENT_INBOX, payload.model_dump(mode="json")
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
