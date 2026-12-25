from __future__ import annotations

import asyncio
from typing import TYPE_CHECKING

from apollo_plugin.chat import activity, conversations, event_broadcaster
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
        self.delivered: asyncio.Queue[tuple[str, dict[str, object]]] = asyncio.Queue()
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
        self.delivered.put_nowait((method, dict(params)))


class TestSessionEventHubAndPublisher:
    def test_should_send_saved_activity_instead_of_replaying_nested_calls(self) -> None:
        async def run() -> None:
            hub = event_broadcaster.SessionEventHub()
            publisher = event_broadcaster.RpcChatEventPublisher(
                hub, invalidate=lambda _id: None
            )
            phone = _RecordingEventSender()
            await hub.register(phone)
            nested = activity.ActivityStep(
                "nested",
                activity.StepKind.TOOL,
                activity.StepStatus.COMPLETED,
                tool_name="read_file",
            )
            saved = activity.ActivityStep(
                "parent",
                activity.StepKind.TOOL,
                activity.StepStatus.COMPLETED,
                tool_name="execute_code",
                result="done",
            )
            await publisher.publish_step(activity.StepEvent("trip", nested))
            await publisher.publish_message(
                chat_domain.ChatMessageEvent(
                    "trip",
                    chat_domain.MessageRole.ASSISTANT,
                    "Done",
                    3,
                    message_id=7,
                    steps=(saved,),
                )
            )
            assert [method for method, _ in phone.events] == [rpc_domain.EVENT_MESSAGE]
            assert phone.events[0][1]["activity"] == {
                "steps": [
                    {
                        "step_id": "parent",
                        "kind": "tool",
                        "status": "completed",
                        "tool_name": "execute_code",
                        "result": "done",
                        "text": None,
                        "duration_ms": None,
                        "arguments": None,
                        "error": None,
                    }
                ]
            }

        asyncio.run(run())

    def test_should_only_replay_activity_after_the_steer_when_opening_a_chat(
        self,
    ) -> None:
        async def run() -> None:
            hub = event_broadcaster.SessionEventHub()
            publisher = event_broadcaster.RpcChatEventPublisher(
                hub, invalidate=lambda _id: None
            )
            phone = _RecordingEventSender()
            await hub.register(phone)
            before = activity.ActivityStep(
                "first",
                activity.StepKind.THOUGHT,
                activity.StepStatus.COMPLETED,
                text="Checking",
            )
            after = activity.ActivityStep(
                "second",
                activity.StepKind.THOUGHT,
                activity.StepStatus.COMPLETED,
                text="Filtering",
            )
            await publisher.publish_step(activity.StepEvent("trip", before))
            await publisher.publish_message(
                chat_domain.ChatMessageEvent(
                    "trip",
                    chat_domain.MessageRole.USER,
                    "Direct only",
                    1,
                    message_id=2,
                    client_message_id="filter",
                    steps=(before,),
                )
            )
            await publisher.publish_step(activity.StepEvent("trip", after))
            await hub.set_visibility(phone, rpc_domain.SessionVisibility("trip"))
            assert [method for method, _ in phone.events] == [
                rpc_domain.EVENT_MESSAGE,
                rpc_domain.EVENT_ACTIVITY,
            ]
            assert phone.events[-1][1] == {
                "steps": [
                    {
                        "conversation_id": "trip",
                        "step_id": "second",
                        "kind": "thought",
                        "status": "completed",
                        "duration_ms": None,
                        "text": "Filtering",
                        "tool_name": None,
                        "arguments": None,
                        "result": None,
                        "error": None,
                    }
                ]
            }

        asyncio.run(run())

    def test_should_keep_missed_activity_through_a_status_notice(self) -> None:
        async def run() -> None:
            hub = event_broadcaster.SessionEventHub()
            publisher = event_broadcaster.RpcChatEventPublisher(
                hub, invalidate=lambda _id: None
            )
            phone = _RecordingEventSender()
            await hub.register(phone)
            step = activity.ActivityStep(
                "search",
                activity.StepKind.TOOL,
                activity.StepStatus.COMPLETED,
                tool_name="web_search",
            )
            await publisher.publish_step(activity.StepEvent("trip", step))
            await publisher.publish_message(
                chat_domain.ChatMessageEvent(
                    "trip", chat_domain.MessageRole.ASSISTANT, "Model fallback", 2
                )
            )
            assert [method for method, _ in phone.events] == [rpc_domain.EVENT_MESSAGE]
            await hub.set_visibility(phone, rpc_domain.SessionVisibility("trip"))
            assert [method for method, _ in phone.events] == [
                rpc_domain.EVENT_MESSAGE,
                rpc_domain.EVENT_ACTIVITY,
            ]

        asyncio.run(run())

    def test_should_stream_step_text_to_watchers_and_replay_the_whole_step_later(
        self,
    ) -> None:
        async def run() -> tuple[
            list[tuple[str, dict[str, object]]],
            list[tuple[str, dict[str, object]]],
        ]:
            hub = event_broadcaster.SessionEventHub()
            publisher = event_broadcaster.RpcChatEventPublisher(
                hub, invalidate=lambda _id: None
            )
            watching = _RecordingEventSender()
            elsewhere = _RecordingEventSender()
            await hub.register(watching)
            await hub.register(elsewhere)
            await hub.set_visibility(watching, rpc_domain.SessionVisibility("trip"))
            started = activity.ActivityStep(
                "reasoning-t-1",
                activity.StepKind.THOUGHT,
                activity.StepStatus.RUNNING,
                text="Weighing",
            )
            await publisher.publish_step(activity.StepEvent("trip", started))
            await publisher.publish_step_delta(
                activity.StepDeltaEvent(
                    "trip",
                    activity.ActivityStep(
                        "reasoning-t-1",
                        activity.StepKind.THOUGHT,
                        activity.StepStatus.RUNNING,
                        text="Weighing two trains 🚆",
                    ),
                    " two trains 🚆",
                )
            )
            await hub.set_visibility(elsewhere, rpc_domain.SessionVisibility("trip"))
            return watching.events, elsewhere.events

        watched, replayed = asyncio.run(run())

        assert watched == [
            (
                rpc_domain.EVENT_STEP,
                {
                    "conversation_id": "trip",
                    "step_id": "reasoning-t-1",
                    "kind": "thought",
                    "status": "running",
                    "duration_ms": None,
                    "text": "Weighing",
                    "tool_name": None,
                    "arguments": None,
                    "result": None,
                    "error": None,
                },
            ),
            (
                rpc_domain.EVENT_STEP_DELTA,
                {
                    "conversation_id": "trip",
                    "step_id": "reasoning-t-1",
                    "delta": " two trains 🚆",
                },
            ),
        ]
        assert replayed == [
            (
                rpc_domain.EVENT_ACTIVITY,
                {
                    "steps": [
                        {
                            "conversation_id": "trip",
                            "step_id": "reasoning-t-1",
                            "kind": "thought",
                            "status": "running",
                            "duration_ms": None,
                            "text": "Weighing two trains 🚆",
                            "tool_name": None,
                            "arguments": None,
                            "result": None,
                            "error": None,
                        }
                    ]
                },
            )
        ]

    def test_should_order_a_promotion_before_live_text_and_cancel_stale_previews(
        self,
    ) -> None:
        async def run() -> None:
            hub = event_broadcaster.SessionEventHub()
            publisher = event_broadcaster.RpcChatEventPublisher(
                hub, invalidate=lambda _id: None
            )
            gate = asyncio.Event()
            phone = _SlowEventSender(gate)
            hub.set_catchup_events_factory(
                tuple,
                stream_snapshot=lambda key: chat_domain.DeltaEvent(
                    key, "A", reset=True
                ),
            )
            await hub.register(phone)
            select = rpc_domain.SessionVisibility("trip")
            preview = rpc_domain.SessionVisibility(previews=frozenset({"trip"}))
            promotion = asyncio.create_task(hub.set_visibility(phone, select))
            await asyncio.sleep(0)
            update = asyncio.create_task(
                publisher.publish_delta(chat_domain.DeltaEvent("trip", "B"))
            )
            await asyncio.sleep(0)
            gate.set()
            await asyncio.gather(promotion, update)
            await hub.set_visibility(phone, preview)
            await publisher.publish_delta(chat_domain.DeltaEvent("trip", "hidden"))
            await hub.set_visibility(phone, rpc_domain.SessionVisibility())
            await hub.set_visibility(phone, select)
            await publisher.publish_delta(chat_domain.DeltaEvent("trip", "C"))
            assert [
                (params["delta"], params["reset"]) for _, params in phone.events
            ] == [
                ("A", True),
                ("B", False),
                ("A", True),
                ("A", True),
                ("C", False),
            ]

        asyncio.run(run())

    def test_should_bound_preview_bursts_and_keep_essential_events_for_every_session(
        self,
    ) -> None:
        async def run() -> None:
            hub = event_broadcaster.SessionEventHub()
            publisher = event_broadcaster.RpcChatEventPublisher(
                hub, invalidate=lambda _id: None
            )
            full, preview, background = (_RecordingEventSender() for _ in range(3))
            for phone in (full, preview, background):
                await hub.register(phone)
            await hub.set_visibility(full, rpc_domain.SessionVisibility("trip"))
            await hub.set_visibility(
                preview, rpc_domain.SessionVisibility(previews=frozenset({"trip"}))
            )
            await publisher.publish_turn(
                chat_domain.TurnEvent("trip", chat_domain.TurnStatus.STARTED, 1)
            )
            for _ in range(100):
                await publisher.publish_delta(chat_domain.DeltaEvent("trip", "é"))
            for method in ("prompt", "prompt_closed", "inbox", "pending_message"):
                await hub.broadcast(method, {"conversation_id": "trip"})
            await publisher.publish_message(
                chat_domain.ChatMessageEvent(
                    "trip", chat_domain.MessageRole.ASSISTANT, "é" * 100, 101
                )
            )
            await publisher.publish_turn(
                chat_domain.TurnEvent("trip", chat_domain.TurnStatus.FINISHED, 102)
            )
            assert [name for name, _ in background.events] == [
                "turn",
                "prompt",
                "prompt_closed",
                "inbox",
                "pending_message",
                "message",
                "turn",
            ]
            assert [
                event for event in full.events if event[0] != "delta"
            ] == background.events
            assert [
                event for event in preview.events if event[0] != "delta"
            ] == background.events
            assert [
                params["delta"] for name, params in full.events if name == "delta"
            ] == ["é"] * 100
            assert [
                params["delta"] for name, params in preview.events if name == "delta"
            ] == ["é"]

        asyncio.run(run())

    def test_should_broadcast_turn_and_message_events_to_all_healthy_sessions(
        self,
    ) -> None:
        hub = event_broadcaster.SessionEventHub()
        publisher = event_broadcaster.RpcChatEventPublisher(
            hub, invalidate=lambda _id: None
        )
        healthy_one = _RecordingEventSender()
        failing = _RecordingEventSender(fail_with=ConnectionResetError("closed"))
        healthy_two = _RecordingEventSender()

        async def _emit() -> None:
            await hub.register(healthy_one)
            await hub.register(failing)
            await hub.register(healthy_two)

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

    def test_should_not_hold_up_other_devices_while_one_is_stalled(self) -> None:
        async def run() -> None:
            hub = event_broadcaster.SessionEventHub(lag_threshold_seconds=0.01)
            connection_recovers = asyncio.Event()
            stalled = _SlowEventSender(connection_recovers)
            healthy = _RecordingEventSender()
            await hub.register(stalled)
            await hub.register(healthy)

            async with asyncio.timeout(1):
                for number in range(200):
                    await hub.broadcast("tick", {"number": number})

            expected = [("tick", {"number": number}) for number in range(200)]
            assert healthy.events == expected
            assert stalled.events == []

            connection_recovers.set()
            async with asyncio.timeout(1):
                caught_up = [await stalled.delivered.get() for _ in expected]
            assert caught_up == expected

        asyncio.run(run())

    def test_should_wait_for_a_device_again_once_it_has_caught_up(self) -> None:
        async def run() -> None:
            hub = event_broadcaster.SessionEventHub(lag_threshold_seconds=0.01)
            connection_recovers = asyncio.Event()
            phone = _SlowEventSender(connection_recovers)
            await hub.register(phone)
            await hub.broadcast("tick", {"number": 1})
            connection_recovers.set()
            async with asyncio.timeout(1):
                await phone.delivered.get()
            await asyncio.sleep(0.01)

            await hub.broadcast("tick", {"number": 2})

            assert phone.events == [("tick", {"number": 1}), ("tick", {"number": 2})]

        asyncio.run(run())

    def test_should_drop_waiting_events_when_a_stalled_device_disconnects(self) -> None:
        async def run() -> None:
            hub = event_broadcaster.SessionEventHub(lag_threshold_seconds=0.01)
            connection_ends = asyncio.Event()
            phone = _SlowEventSender(connection_ends)
            await hub.register(phone)
            for number in range(3):
                await hub.broadcast("tick", {"number": number})

            hub.unregister(phone)
            connection_ends.set()
            await asyncio.sleep(0.01)

            assert phone.events == [("tick", {"number": 0})]

        asyncio.run(run())

    def test_should_deliver_catchup_before_live_deltas_when_reopening_a_chat(
        self,
    ) -> None:
        async def _scenario() -> list[tuple[str, dict[str, object]]]:
            hub = event_broadcaster.SessionEventHub()
            publisher = event_broadcaster.RpcChatEventPublisher(
                hub, invalidate=lambda _id: None
            )
            snapshots = [
                chat_domain.ActiveTurnSnapshot(
                    conversation_id="conv-stream",
                    started_timestamp_ms=1_700_000_000_000,
                    client_message_id="msg-1",
                    accumulated_text="Partial answer ",
                ),
            ]
            hub.set_catchup_events_factory(
                stream_snapshot=lambda key: chat_domain.DeltaEvent(
                    key, "Partial answer ", reset=True
                ),
                factory=lambda: publisher.build_catchup_events(snapshots),
            )

            gate = asyncio.Event()
            reconnecting = _SlowEventSender(gate)
            register_task = asyncio.create_task(hub.register(reconnecting))
            await asyncio.sleep(0)
            selection = asyncio.create_task(
                hub.set_visibility(
                    reconnecting, rpc_domain.SessionVisibility("conv-stream")
                )
            )
            await asyncio.sleep(0)

            broadcast_task = asyncio.create_task(
                publisher.publish_delta(
                    chat_domain.DeltaEvent(
                        conversation_id="conv-stream",
                        delta="continues.",
                        reset=False,
                    ),
                ),
            )
            await asyncio.sleep(0)
            gate.set()
            await asyncio.gather(register_task, selection, broadcast_task)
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
                    "reset": True,
                },
            ),
            (
                rpc_domain.EVENT_DELTA,
                {
                    "conversation_id": "conv-stream",
                    "delta": "continues.",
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

    def test_should_broadcast_conversation_updated_and_deleted_events(self) -> None:
        hub = event_broadcaster.SessionEventHub()
        publisher = event_broadcaster.RpcChatEventPublisher(
            hub, invalidate=lambda _id: None
        )
        device = _RecordingEventSender()

        async def _emit() -> None:
            await hub.register(device)
            await publisher.publish_conversation(
                conversations.ConversationEvent(
                    conversation_id="conv-1",
                    action=conversations.ConversationEventAction.UPDATED,
                    title="NAS Cleanup",
                    latest_message_id=12,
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
                    "latest_message_id": 12,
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
                    "latest_message_id": None,
                    "updated_at_ms": None,
                },
            ),
        ]
