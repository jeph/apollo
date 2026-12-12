from __future__ import annotations

import asyncio
from typing import TYPE_CHECKING

from apollo_plugin.chat import domain as chat_domain
from apollo_plugin.chat import event_broadcaster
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


class TestSessionEventHubAndPublisher:
    def test_should_broadcast_turn_and_message_events_to_all_healthy_sessions(
        self,
    ) -> None:
        hub = event_broadcaster.SessionEventHub()
        publisher = event_broadcaster.RpcChatEventPublisher(hub)
        healthy_one = _RecordingEventSender()
        failing = _RecordingEventSender(fail_with=ConnectionResetError("closed"))
        healthy_two = _RecordingEventSender()

        hub.register(healthy_one)
        hub.register(failing)
        hub.register(healthy_two)
        assert hub.active_session_count == 3

        async def _emit() -> None:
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
