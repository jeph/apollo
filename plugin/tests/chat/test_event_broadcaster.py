from __future__ import annotations

import asyncio
from typing import TYPE_CHECKING

from apollo_plugin.chat import conversations, event_broadcaster
from apollo_plugin.chat import domain as chat_domain
from apollo_plugin.rpc import domain as rpc_domain

if TYPE_CHECKING:
    from collections.abc import Mapping


class _RecordingEventSender:
    def __init__(self, *, fail_with: Exception | None = None) -> None:
        self.events: list[tuple[str, dict[str, object]]] = []
        self._fail_with = fail_with

    async def send_event(
        self,
        method: str,
        params: Mapping[str, object],
    ) -> None:
        if self._fail_with is not None:
            raise self._fail_with
        self.events.append((method, dict(params)))


class _SlowEventSender:
    def __init__(self, first_event_gate: asyncio.Event) -> None:
        self.events: list[tuple[str, dict[str, object]]] = []
        self._first_event_gate = first_event_gate
        self._delayed_once = False

    async def send_event(
        self,
        method: str,
        params: Mapping[str, object],
    ) -> None:
        if not self._delayed_once:
            self._delayed_once = True
            await self._first_event_gate.wait()
        self.events.append((method, dict(params)))


class TestSessionEventHubAndPublisher:
    def test_should_broadcast_turn_and_message_events_to_all_healthy_sessions(
        self,
    ) -> None:
        hub = event_broadcaster.SessionEventHub()
        publisher = event_broadcaster.RpcChatEventPublisher(hub)
        healthy_one = _RecordingEventSender()
        failing = _RecordingEventSender(fail_with=ConnectionResetError("closed"))
        healthy_two = _RecordingEventSender()

        async def _emit() -> None:
            await hub.register(healthy_one)
            await hub.register(failing)
            await hub.register(healthy_two)
            assert hub.active_session_count == 3

            await publisher.publish_turn(
                chat_domain.TurnEvent(
                    conversation_id="conv-1",
                    status=chat_domain.TurnStatus.STARTED,
                    timestamp_ms=1_700_000_000_000,
                    client_message_id="msg-1",
                ),
            )
            await publisher.publish_message(
                chat_domain.ChatMessageEvent(
                    conversation_id="conv-1",
                    role=chat_domain.MessageRole.ASSISTANT,
                    content="Hello back",
                    timestamp_ms=1_700_000_001_000,
                    message_id=42,
                ),
            )
            hub.unregister(healthy_two)
            await publisher.publish_turn(
                chat_domain.TurnEvent(
                    conversation_id="conv-1",
                    status=chat_domain.TurnStatus.FINISHED,
                    timestamp_ms=1_700_000_002_000,
                    client_message_id="msg-1",
                ),
            )

        asyncio.run(_emit())

        expected_first_two = [
            (
                rpc_domain.EVENT_TURN,
                {
                    "conversation_id": "conv-1",
                    "status": "started",
                    "timestamp_ms": 1_700_000_000_000,
                    "client_message_id": "msg-1",
                    "error": None,
                },
            ),
            (
                rpc_domain.EVENT_MESSAGE,
                {
                    "conversation_id": "conv-1",
                    "role": "assistant",
                    "content": "Hello back",
                    "timestamp_ms": 1_700_000_001_000,
                    "message_id": 42,
                    "client_message_id": None,
                },
            ),
        ]
        assert healthy_two.events == expected_first_two
        assert healthy_one.events == [
            *expected_first_two,
            (
                rpc_domain.EVENT_TURN,
                {
                    "conversation_id": "conv-1",
                    "status": "finished",
                    "timestamp_ms": 1_700_000_002_000,
                    "client_message_id": "msg-1",
                    "error": None,
                },
            ),
        ]
        assert hub.active_session_count == 2

    def test_should_deliver_catchup_before_subsequent_live_deltas_on_register(
        self,
    ) -> None:
        async def _scenario() -> list[tuple[str, dict[str, object]]]:
            hub = event_broadcaster.SessionEventHub()
            publisher = event_broadcaster.RpcChatEventPublisher(hub)
            snapshots = [
                chat_domain.ActiveTurnSnapshot(
                    conversation_id="conv-stream",
                    started_timestamp_ms=1_700_000_000_000,
                    client_message_id="msg-1",
                    accumulated_text="Partial answer ",
                ),
            ]
            hub.set_catchup_events_factory(
                lambda: publisher.build_catchup_events(
                    snapshots,
                    timestamp_ms=1_700_000_000_500,
                ),
            )

            gate = asyncio.Event()
            reconnecting = _SlowEventSender(gate)
            register_task = asyncio.create_task(hub.register(reconnecting))
            await asyncio.sleep(0)

            broadcast_task = asyncio.create_task(
                publisher.publish_delta(
                    chat_domain.DeltaEvent(
                        conversation_id="conv-stream",
                        delta="continues.",
                        timestamp_ms=1_700_000_000_600,
                        reset=False,
                    ),
                ),
            )
            await asyncio.sleep(0)
            gate.set()
            await asyncio.gather(register_task, broadcast_task)
            return reconnecting.events

        events = asyncio.run(_scenario())

        assert events == [
            (
                rpc_domain.EVENT_TURN,
                {
                    "conversation_id": "conv-stream",
                    "status": "started",
                    "timestamp_ms": 1_700_000_000_000,
                    "client_message_id": "msg-1",
                    "error": None,
                },
            ),
            (
                rpc_domain.EVENT_DELTA,
                {
                    "conversation_id": "conv-stream",
                    "delta": "Partial answer ",
                    "timestamp_ms": 1_700_000_000_500,
                    "reset": True,
                },
            ),
            (
                rpc_domain.EVENT_DELTA,
                {
                    "conversation_id": "conv-stream",
                    "delta": "continues.",
                    "timestamp_ms": 1_700_000_000_600,
                    "reset": False,
                },
            ),
        ]

    def test_should_schedule_and_cancel_delta_flush_tasks_cleanly(self) -> None:
        async def _scenario() -> list[str]:
            scheduler = event_broadcaster.AsyncioDeltaFlushScheduler()
            ran: list[str] = []

            async def _cancelled() -> None:
                ran.append("cancelled")

            async def _fired() -> None:
                ran.append("fired")

            async def _immediate() -> None:
                ran.append("immediate")

            handle = scheduler.schedule_later(10.0, _cancelled)
            handle.cancel()
            scheduler.schedule_later(0.0, _fired)
            scheduler.schedule_soon(_immediate)
            await asyncio.sleep(0.01)
            scheduler.close()
            return ran

        ran = asyncio.run(_scenario())

        assert sorted(ran) == ["fired", "immediate"]

    def test_should_broadcast_conversation_created_updated_and_deleted_events(
        self,
    ) -> None:
        hub = event_broadcaster.SessionEventHub()
        publisher = event_broadcaster.RpcChatEventPublisher(hub)
        device = _RecordingEventSender()

        async def _emit() -> None:
            await hub.register(device)
            await publisher.publish_conversation(
                conversations.ConversationEvent(
                    conversation_id="conv-1",
                    action=conversations.ConversationEventAction.UPDATED,
                    title="NAS Cleanup",
                    title_source=conversations.TitleSource.LLM,
                    latest_message_id=12,
                    created_at_ms=1_700_000_000_000,
                    updated_at_ms=1_700_000_005_000,
                    timestamp_ms=1_700_000_006_000,
                ),
            )
            await publisher.publish_conversation(
                conversations.ConversationEvent(
                    conversation_id="conv-1",
                    action=conversations.ConversationEventAction.DELETED,
                    timestamp_ms=1_700_000_010_000,
                ),
            )

        asyncio.run(_emit())

        assert device.events == [
            (
                rpc_domain.EVENT_CONVERSATION,
                {
                    "conversation_id": "conv-1",
                    "action": "updated",
                    "timestamp_ms": 1_700_000_006_000,
                    "title": "NAS Cleanup",
                    "title_source": "llm",
                    "latest_message_id": 12,
                    "created_at_ms": 1_700_000_000_000,
                    "updated_at_ms": 1_700_000_005_000,
                },
            ),
            (
                rpc_domain.EVENT_CONVERSATION,
                {
                    "conversation_id": "conv-1",
                    "action": "deleted",
                    "timestamp_ms": 1_700_000_010_000,
                    "title": None,
                    "title_source": None,
                    "latest_message_id": None,
                    "created_at_ms": None,
                    "updated_at_ms": None,
                },
            ),
        ]
