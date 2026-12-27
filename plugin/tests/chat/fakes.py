from __future__ import annotations

import dataclasses
from typing import TYPE_CHECKING

from apollo_plugin.chat import conversations
from apollo_plugin.chat import domain as chat_domain

if TYPE_CHECKING:
    import asyncio
    import datetime as dt
    from collections.abc import Callable, Coroutine

    from apollo_plugin.chat import activity


@dataclasses.dataclass
class ManualTimer:
    delay: float
    callback: Callable[[], Coroutine[object, object, None]]
    cancelled: bool = False

    def cancel(self) -> None:
        self.cancelled = True


class ManualScheduler:
    def __init__(self) -> None:
        self.delayed: list[ManualTimer] = []
        self.immediate: list[Callable[[], Coroutine[object, object, None]]] = []

    def schedule_later(
        self,
        delay_seconds: float,
        callback: Callable[[], Coroutine[object, object, None]],
    ) -> ManualTimer:
        timer = ManualTimer(delay_seconds, callback)
        self.delayed.append(timer)
        return timer

    def schedule_soon(
        self,
        callback: Callable[[], Coroutine[object, object, None]],
    ) -> None:
        self.immediate.append(callback)

    async def run_immediate(self) -> int:
        ran = 0
        while self.immediate:
            callback = self.immediate.pop(0)
            await callback()
            ran += 1
        return ran


class MemoryDedupStore:
    def __init__(self) -> None:
        self.rows: dict[str, dt.datetime] = {}

    def try_record(self, client_message_id: str, created_at: dt.datetime) -> bool:
        if client_message_id in self.rows:
            return False
        self.rows[client_message_id] = created_at
        return True

    def delete(self, client_message_id: str) -> None:
        self.rows.pop(client_message_id, None)

    def prune_older_than(self, cutoff: dt.datetime) -> int:
        expired = [
            msg_id for msg_id, created_at in self.rows.items() if created_at < cutoff
        ]
        for msg_id in expired:
            del self.rows[msg_id]
        return len(expired)


class RecordingDispatcher:
    def __init__(
        self,
        *,
        error: Exception | None = None,
        stop_result: bool = True,
    ) -> None:
        self.dispatched: list[chat_domain.InboundChatMessage] = []
        self.stopped: list[tuple[str, chat_domain.AuthenticatedSender]] = []
        self.error = error
        self.stop_result = stop_result
        self.pending_kind: chat_domain.PendingKind | None = None

    async def dispatch_message(
        self,
        message: chat_domain.InboundChatMessage,
    ) -> chat_domain.PendingKind | None:
        if self.error is not None:
            raise self.error
        self.dispatched.append(message)
        return self.pending_kind

    async def cancel_queued(
        self,
        conversation_id: str,
        client_message_id: str,
        *,
        sender: chat_domain.AuthenticatedSender,
    ) -> bool:
        for message in self.dispatched:
            if (
                message.conversation_id == conversation_id
                and message.client_message_id == client_message_id
                and message.sender == sender
            ):
                self.dispatched.remove(message)
                return True
        return False

    async def stop_conversation(
        self,
        conversation_id: str,
        *,
        sender: chat_domain.AuthenticatedSender,
    ) -> bool:
        if self.error is not None:
            raise self.error
        self.stopped.append((conversation_id, sender))
        return self.stop_result


class RecordingPublisher:
    def __init__(self) -> None:
        self.turns: list[chat_domain.TurnEvent] = []
        self.messages: list[chat_domain.ChatMessageEvent] = []
        self.deltas: list[chat_domain.DeltaEvent] = []
        self.steps: list[activity.StepEvent] = []
        self.step_deltas: list[activity.StepDeltaEvent] = []
        self.timeline: list[object] = []
        self.on_message: Callable[[], None] = lambda: None

    async def publish_turn(self, event: chat_domain.TurnEvent) -> None:
        self.turns.append(event)
        self.timeline.append(event)

    async def publish_message(self, event: chat_domain.ChatMessageEvent) -> None:
        self.messages.append(event)
        self.timeline.append(event)
        self.on_message()

    async def publish_delta(self, event: chat_domain.DeltaEvent) -> None:
        self.deltas.append(event)
        self.timeline.append(event)

    async def publish_step(self, event: activity.StepEvent) -> None:
        self.steps.append(event)
        self.timeline.append(event)

    async def publish_step_delta(self, event: activity.StepDeltaEvent) -> None:
        self.step_deltas.append(event)
        self.timeline.append(event)


class MemoryConversationStore:
    def __init__(
        self,
        initial: dict[str, conversations.ConversationSummary] | None = None,
    ) -> None:
        self.items: dict[str, conversations.ConversationSummary] = (
            dict(initial) if initial is not None else {}
        )
        self.get_calls: list[str] = []
        self.rename_error: Exception | None = None
        self.delete_error: Exception | None = None
        self.delete_gate: asyncio.Event | None = None
        self.get_gate: asyncio.Event | None = None
        self.get_started: asyncio.Event | None = None

    async def list_conversations(self) -> tuple[conversations.ConversationSummary, ...]:
        return tuple(
            sorted(
                self.items.values(),
                key=lambda item: item.updated_at_ms,
                reverse=True,
            ),
        )

    async def get_conversation(
        self,
        conversation_id: str,
    ) -> conversations.ConversationSummary | None:
        self.get_calls.append(conversation_id)
        summary = self.items.get(conversation_id)
        if self.get_started is not None:
            self.get_started.set()
        if self.get_gate is not None:
            await self.get_gate.wait()
        return summary

    async def rename_conversation(
        self,
        conversation_id: str,
        title: str,
    ) -> conversations.ConversationSummary:
        if self.rename_error is not None:
            raise self.rename_error
        existing = self.items.get(conversation_id)
        if existing is None:
            msg = f"conversation {conversation_id!r} not found"
            raise conversations.ConversationNotFoundError(msg)
        for other_id, other in self.items.items():
            if other_id != conversation_id and other.title == title:
                msg = f"Title '{title}' is already in use by session {other_id}"
                raise conversations.ConversationConflictError(msg)
        updated = conversations.ConversationSummary(
            conversation_id=conversation_id,
            title=title,
            is_title_final=True,
            latest_message_id=existing.latest_message_id,
            latest_message_preview=existing.latest_message_preview,
            updated_at_ms=existing.updated_at_ms,
        )
        self.items[conversation_id] = updated
        return updated

    async def delete_conversation(self, conversation_id: str) -> bool:
        if self.delete_error is not None:
            raise self.delete_error
        deleted = self.items.pop(conversation_id, None) is not None
        if self.delete_gate is not None:
            await self.delete_gate.wait()
        return deleted
