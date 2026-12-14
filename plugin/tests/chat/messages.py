from __future__ import annotations

import dataclasses
from typing import TYPE_CHECKING

if TYPE_CHECKING:
    from apollo_plugin.chat import domain


class MemoryMessages:
    def __init__(self) -> None:
        self.events: dict[int, domain.ChatMessageEvent] = {}

    def contains_client(self, client_message_id: str) -> bool:
        return any(
            event.client_message_id == client_message_id
            or client_message_id in event.merged_client_message_ids
            for event in self.events.values()
        )

    def save(self, event: domain.ChatMessageEvent) -> domain.ChatMessageEvent:
        message_id = event.message_id or len(self.events) + 1
        saved = dataclasses.replace(event, message_id=message_id)
        self.events[message_id] = saved
        return saved
