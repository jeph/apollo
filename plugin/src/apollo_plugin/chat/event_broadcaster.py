from __future__ import annotations

import logging
from typing import TYPE_CHECKING

from apollo_plugin.noise import domain as noise_domain
from apollo_plugin.relay import domain as relay_domain
from apollo_plugin.rpc import domain as rpc_domain
from apollo_plugin.rpc import wire_models

if TYPE_CHECKING:
    from collections.abc import Mapping

    from apollo_plugin.chat import domain as chat_domain

_LOGGER = logging.getLogger(__name__)
_BROADCAST_DELIVERY_ERRORS = (
    noise_domain.NoiseSessionError,
    relay_domain.RelayTransportError,
    OSError,
    RuntimeError,
)


class SessionEventHub:
    def __init__(self) -> None:
        self._senders: list[rpc_domain.EventSender] = []

    @property
    def active_session_count(self) -> int:
        return len(self._senders)

    def register(self, sender: rpc_domain.EventSender) -> None:
        if sender not in self._senders:
            self._senders.append(sender)

    def unregister(self, sender: rpc_domain.EventSender) -> None:
        if sender in self._senders:
            self._senders.remove(sender)

    async def broadcast(
        self,
        method: str,
        params: Mapping[str, object],
    ) -> None:
        for sender in list(self._senders):
            try:
                await sender.send_event(method, params)
            except _BROADCAST_DELIVERY_ERRORS as exc:
                _LOGGER.warning(
                    "failed to broadcast %s event to a connected device: %s",
                    method,
                    exc,
                )


class RpcChatEventPublisher:
    def __init__(self, hub: SessionEventHub) -> None:
        self._hub = hub

    async def publish_turn(self, event: chat_domain.TurnEvent) -> None:
        wire_payload = wire_models.TurnEventParams(
            conversation_id=event.conversation_id,
            status=wire_models.WireTurnStatus(event.status.value),
            timestamp_ms=event.timestamp_ms,
            client_message_id=event.client_message_id,
            error=event.error,
        )
        await self._hub.broadcast(
            rpc_domain.EVENT_TURN,
            wire_payload.model_dump(mode="json"),
        )

    async def publish_message(self, event: chat_domain.ChatMessageEvent) -> None:
        wire_payload = wire_models.MessageEventParams(
            conversation_id=event.conversation_id,
            role=wire_models.WireMessageRole(event.role.value),
            content=event.content,
            timestamp_ms=event.timestamp_ms,
            message_id=event.message_id,
            client_message_id=event.client_message_id,
        )
        await self._hub.broadcast(
            rpc_domain.EVENT_MESSAGE,
            wire_payload.model_dump(mode="json"),
        )
