from __future__ import annotations

import asyncio
import datetime as dt
from typing import TYPE_CHECKING

import pytest

from apollo_plugin.chat import domain as chat_domain

if TYPE_CHECKING:
    from collections.abc import Callable, Coroutine

_FIXED_TIME = dt.datetime(2026, 12, 11, 15, 30, 0, tzinfo=dt.UTC)
_FIXED_TIME_MS = round(_FIXED_TIME.timestamp() * 1000)
_DEFAULT_SENDER = chat_domain.AuthenticatedSender(
    device_id="dev-iphone",
    device_name="Jeph's iPhone",
)


class _InMemoryDedupStore:
    def __init__(self) -> None:
        self.rows: dict[str, tuple[str, dt.datetime]] = {}

    def try_record(
        self,
        client_message_id: str,
        conversation_id: str,
        created_at: dt.datetime,
    ) -> bool:
        if client_message_id in self.rows:
            return False
        self.rows[client_message_id] = (conversation_id, created_at)
        return True

    def delete(self, client_message_id: str) -> None:
        self.rows.pop(client_message_id, None)

    def prune_older_than(self, cutoff: dt.datetime) -> int:
        expired = [
            msg_id
            for msg_id, (_, created_at) in self.rows.items()
            if created_at < cutoff
        ]
        for msg_id in expired:
            del self.rows[msg_id]
        return len(expired)


class _RecordingDispatcher:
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

    async def dispatch_message(
        self,
        message: chat_domain.InboundChatMessage,
    ) -> None:
        if self.error is not None:
            raise self.error
        self.dispatched.append(message)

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


class _RecordingPublisher:
    def __init__(self) -> None:
        self.turns: list[chat_domain.TurnEvent] = []
        self.messages: list[chat_domain.ChatMessageEvent] = []
        self.deltas: list[chat_domain.DeltaEvent] = []

    async def publish_turn(self, event: chat_domain.TurnEvent) -> None:
        self.turns.append(event)

    async def publish_message(self, event: chat_domain.ChatMessageEvent) -> None:
        self.messages.append(event)

    async def publish_delta(self, event: chat_domain.DeltaEvent) -> None:
        self.deltas.append(event)


class _ManualTimerHandle:
    def __init__(self) -> None:
        self.cancelled = False

    def cancel(self) -> None:
        self.cancelled = True


class _ManualFlushScheduler:
    def __init__(self) -> None:
        self.delayed: list[
            tuple[
                float,
                Callable[[], Coroutine[object, object, None]],
                _ManualTimerHandle,
            ]
        ] = []
        self.immediate: list[Callable[[], Coroutine[object, object, None]]] = []

    def schedule_later(
        self,
        delay_seconds: float,
        callback: Callable[[], Coroutine[object, object, None]],
    ) -> chat_domain.TimerHandle:
        handle = _ManualTimerHandle()
        self.delayed.append((delay_seconds, callback, handle))
        return handle

    def schedule_soon(
        self,
        callback: Callable[[], Coroutine[object, object, None]],
    ) -> None:
        self.immediate.append(callback)

    async def run_immediate(self) -> None:
        while self.immediate:
            callback = self.immediate.pop(0)
            await callback()

    async def run_delayed(self) -> None:
        pending = list(self.delayed)
        self.delayed.clear()
        for _, callback, handle in pending:
            if not handle.cancelled:
                await callback()


class _FakeTranscriptReader:
    def __init__(
        self,
        by_conversation: dict[str, list[chat_domain.PersistedMessage]] | None = None,
    ) -> None:
        self.by_conversation: dict[str, list[chat_domain.PersistedMessage]] = (
            by_conversation if by_conversation is not None else {}
        )

    async def find_recent_messages(
        self,
        conversation_id: str,
        *,
        limit: int = chat_domain.DEFAULT_TRANSCRIPT_LOOKUP_LIMIT,
    ) -> tuple[chat_domain.PersistedMessage, ...]:
        rows = self.by_conversation.get(conversation_id, [])
        return tuple(rows[-limit:])


def _build_service(
    *,
    dedup_store: _InMemoryDedupStore | None = None,
    dispatcher: _RecordingDispatcher | None = None,
    transcript_reader: _FakeTranscriptReader | None = None,
    scheduler: _ManualFlushScheduler | None = None,
    delta_batch_config: chat_domain.DeltaBatchConfig | None = None,
) -> tuple[
    chat_domain.ChatService,
    _InMemoryDedupStore,
    _RecordingDispatcher,
    _RecordingPublisher,
    _FakeTranscriptReader,
]:
    store = dedup_store if dedup_store is not None else _InMemoryDedupStore()
    disp = dispatcher if dispatcher is not None else _RecordingDispatcher()
    pub = _RecordingPublisher()
    reader = (
        transcript_reader if transcript_reader is not None else _FakeTranscriptReader()
    )
    flush_scheduler = scheduler if scheduler is not None else _ManualFlushScheduler()
    service = chat_domain.ChatService(
        chat_domain.ChatDependencies(
            dedup_store=store,
            dispatcher=disp,
            event_publisher=pub,
            transcript_reader=reader,
            clock=lambda: _FIXED_TIME,
            flush_scheduler=flush_scheduler,
        ),
        delta_batch_config=delta_batch_config,
    )
    return service, store, disp, pub, reader


class TestChatValidation:
    @pytest.mark.parametrize(
        "bad_conversation_id",
        [
            "",
            "   ",
            "inbox",
            "INBOX",
            "conv:with:colon",
            "conv with spaces",
            "../escape",
            "a..b",
            "-leading-dash",
            "x" * (chat_domain.MAX_IDENTIFIER_LENGTH + 1),
        ],
    )
    def test_should_reject_invalid_or_reserved_conversation_ids(
        self,
        bad_conversation_id: str,
    ) -> None:
        with pytest.raises(chat_domain.InvalidChatParamsError):
            chat_domain.validate_conversation_id(bad_conversation_id)

    @pytest.mark.parametrize(
        "bad_client_message_id",
        [
            "",
            "msg with space",
            "msg:colon",
            "a..b",
            "x" * (chat_domain.MAX_IDENTIFIER_LENGTH + 1),
        ],
    )
    def test_should_reject_invalid_client_message_ids(
        self,
        bad_client_message_id: str,
    ) -> None:
        with pytest.raises(chat_domain.InvalidChatParamsError):
            chat_domain.validate_client_message_id(bad_client_message_id)

    def test_should_reject_blank_or_oversized_text_and_preserve_formatting(
        self,
    ) -> None:
        with pytest.raises(chat_domain.InvalidChatParamsError):
            chat_domain.validate_message_text("   \n\t  ")

        oversized = "a" * (chat_domain.MAX_MESSAGE_TEXT_BYTES + 1)
        with pytest.raises(chat_domain.InvalidChatParamsError):
            chat_domain.validate_message_text(oversized)

        formatted = "  ```python\n  print('🚀 hello')\n  ```\n"
        assert chat_domain.validate_message_text(formatted) == formatted


class TestChatService:
    def test_should_dispatch_new_message_record_dedup_and_emit_user_event(
        self,
    ) -> None:
        service, store, dispatcher, publisher, _ = _build_service()

        result = asyncio.run(
            service.send_message(
                chat_domain.SendMessageRequest(
                    conversation_id="conv-01",
                    client_message_id="msg-01",
                    text="Hello Hermes! 🚀",
                ),
                sender=_DEFAULT_SENDER,
            ),
        )

        assert result == chat_domain.SendMessageResult(
            conversation_id="conv-01",
            client_message_id="msg-01",
            deduplicated=False,
        )
        assert dispatcher.dispatched == [
            chat_domain.InboundChatMessage(
                conversation_id="conv-01",
                client_message_id="msg-01",
                text="Hello Hermes! 🚀",
                sender=_DEFAULT_SENDER,
            ),
        ]
        assert "msg-01" in store.rows
        assert publisher.messages == [
            chat_domain.ChatMessageEvent(
                conversation_id="conv-01",
                role=chat_domain.MessageRole.USER,
                content="Hello Hermes! 🚀",
                timestamp_ms=_FIXED_TIME_MS,
                message_id=None,
                client_message_id="msg-01",
            ),
        ]

    def test_should_deduplicate_retried_client_message_id_without_redispatching(
        self,
    ) -> None:
        service, _, dispatcher, publisher, _ = _build_service()
        request = chat_domain.SendMessageRequest(
            conversation_id="conv-01",
            client_message_id="msg-dup-1",
            text="Send once",
        )

        first = asyncio.run(service.send_message(request, sender=_DEFAULT_SENDER))
        second = asyncio.run(service.send_message(request, sender=_DEFAULT_SENDER))

        assert first == chat_domain.SendMessageResult(
            conversation_id="conv-01",
            client_message_id="msg-dup-1",
            deduplicated=False,
        )
        assert second == chat_domain.SendMessageResult(
            conversation_id="conv-01",
            client_message_id="msg-dup-1",
            deduplicated=True,
        )
        assert len(dispatcher.dispatched) == 1
        assert len(publisher.messages) == 1

    def test_should_rollback_dedup_record_when_dispatch_fails_so_retry_succeeds(
        self,
    ) -> None:
        dispatcher = _RecordingDispatcher(
            error=chat_domain.GatewayUnavailableError("offline"),
        )
        service, store, _, publisher, _ = _build_service(dispatcher=dispatcher)
        request = chat_domain.SendMessageRequest(
            conversation_id="conv-01",
            client_message_id="msg-retry-1",
            text="Try again later",
        )

        with pytest.raises(chat_domain.GatewayUnavailableError):
            asyncio.run(service.send_message(request, sender=_DEFAULT_SENDER))

        assert "msg-retry-1" not in store.rows
        assert publisher.messages == []

        dispatcher.error = None
        retried = asyncio.run(service.send_message(request, sender=_DEFAULT_SENDER))

        assert retried == chat_domain.SendMessageResult(
            conversation_id="conv-01",
            client_message_id="msg-retry-1",
            deduplicated=False,
        )
        assert len(dispatcher.dispatched) == 1

    def test_should_prune_expired_dedup_records_before_checking(self) -> None:
        store = _InMemoryDedupStore()
        old_time = (
            _FIXED_TIME
            - chat_domain.DEFAULT_DEDUP_RETENTION
            - dt.timedelta(
                seconds=1,
            )
        )
        store.try_record("msg-expired", "conv-01", old_time)
        service, _, dispatcher, _, _ = _build_service(dedup_store=store)

        result = asyncio.run(
            service.send_message(
                chat_domain.SendMessageRequest(
                    conversation_id="conv-01",
                    client_message_id="msg-expired",
                    text="Fresh send after retention window",
                ),
                sender=_DEFAULT_SENDER,
            ),
        )

        assert result.deduplicated is False
        assert len(dispatcher.dispatched) == 1

    def test_should_emit_persisted_user_and_assistant_message_ids_for_turn(
        self,
    ) -> None:
        reader = _FakeTranscriptReader(by_conversation={"conv-01": []})
        service, _, _, publisher, _ = _build_service(transcript_reader=reader)

        async def _run_turn() -> str:
            await service.on_turn_started("conv-01", client_message_id="msg-1")
            reader.by_conversation["conv-01"].extend(
                [
                    chat_domain.PersistedMessage(
                        message_id=10,
                        role=chat_domain.MessageRole.USER,
                        content="What is 2+2?",
                        timestamp_ms=1_700_000_001_000,
                        platform_message_id="msg-1",
                    ),
                    chat_domain.PersistedMessage(
                        message_id=11,
                        role=chat_domain.MessageRole.ASSISTANT,
                        content="4",
                        timestamp_ms=1_700_000_002_000,
                    ),
                ],
            )
            sent_id = await service.on_assistant_reply(
                "conv-01",
                "4",
                reply_to_client_message_id="msg-1",
            )
            await service.on_turn_completed(
                "conv-01",
                chat_domain.TurnStatus.FINISHED,
                client_message_id="msg-1",
            )
            return sent_id

        returned_id = asyncio.run(_run_turn())

        assert returned_id == "11"
        assert publisher.turns == [
            chat_domain.TurnEvent(
                conversation_id="conv-01",
                status=chat_domain.TurnStatus.STARTED,
                timestamp_ms=_FIXED_TIME_MS,
                client_message_id="msg-1",
            ),
            chat_domain.TurnEvent(
                conversation_id="conv-01",
                status=chat_domain.TurnStatus.FINISHED,
                timestamp_ms=_FIXED_TIME_MS,
                client_message_id="msg-1",
            ),
        ]
        assert publisher.messages == [
            chat_domain.ChatMessageEvent(
                conversation_id="conv-01",
                role=chat_domain.MessageRole.USER,
                content="What is 2+2?",
                timestamp_ms=1_700_000_001_000,
                message_id=10,
                client_message_id="msg-1",
            ),
            chat_domain.ChatMessageEvent(
                conversation_id="conv-01",
                role=chat_domain.MessageRole.ASSISTANT,
                content="4",
                timestamp_ms=1_700_000_002_000,
                message_id=11,
                client_message_id=None,
            ),
        ]

    def test_should_not_steal_previous_message_id_for_unpersisted_command_reply(
        self,
    ) -> None:
        reader = _FakeTranscriptReader(
            by_conversation={
                "conv-01": [
                    chat_domain.PersistedMessage(
                        message_id=10,
                        role=chat_domain.MessageRole.USER,
                        content="hi",
                        timestamp_ms=1_700_000_001_000,
                        platform_message_id="msg-1",
                    ),
                    chat_domain.PersistedMessage(
                        message_id=11,
                        role=chat_domain.MessageRole.ASSISTANT,
                        content="Available commands: /help",
                        timestamp_ms=1_700_000_002_000,
                    ),
                ],
            },
        )
        service, _, _, publisher, _ = _build_service(transcript_reader=reader)

        async def _run_slash_command() -> str:
            await service.on_turn_started("conv-01", client_message_id="msg-cmd")
            return await service.on_assistant_reply(
                "conv-01",
                "Available commands: /help",
                reply_to_client_message_id="msg-cmd",
            )

        returned_id = asyncio.run(_run_slash_command())

        assert returned_id == f"ephemeral-{_FIXED_TIME_MS}"
        assert publisher.messages == [
            chat_domain.ChatMessageEvent(
                conversation_id="conv-01",
                role=chat_domain.MessageRole.ASSISTANT,
                content="Available commands: /help",
                timestamp_ms=_FIXED_TIME_MS,
                message_id=None,
                client_message_id=None,
            ),
        ]


class TestChatServiceStreamingAndStop:
    def test_should_batch_small_deltas_and_flush_immediately_at_byte_threshold(
        self,
    ) -> None:
        scheduler = _ManualFlushScheduler()
        service, _, _, publisher, _ = _build_service(
            scheduler=scheduler,
            delta_batch_config=chat_domain.DeltaBatchConfig(
                interval=dt.timedelta(milliseconds=50),
                max_bytes=12,
            ),
        )

        async def _scenario() -> tuple[chat_domain.ActiveTurnSnapshot, ...]:
            await service.on_turn_started("conv-1", client_message_id="msg-1")
            service.on_stream_delta("conv-1", "Hel", turn_id="turn-1")
            service.on_stream_delta("conv-1", "lo ", turn_id="turn-1")
            assert publisher.deltas == []
            assert len(scheduler.delayed) == 1
            assert scheduler.delayed[0][0] == 0.05

            await scheduler.run_delayed()
            snapshot = service.snapshot_active_turns()

            service.on_stream_delta("conv-1", "🌍🌍🌍", turn_id="turn-1")
            assert len(scheduler.immediate) == 1
            await scheduler.run_immediate()
            return snapshot

        mid_snapshot = asyncio.run(_scenario())

        assert mid_snapshot == (
            chat_domain.ActiveTurnSnapshot(
                conversation_id="conv-1",
                started_timestamp_ms=_FIXED_TIME_MS,
                client_message_id="msg-1",
                accumulated_text="Hello ",
            ),
        )
        assert publisher.deltas == [
            chat_domain.DeltaEvent(
                conversation_id="conv-1",
                delta="Hello ",
                timestamp_ms=_FIXED_TIME_MS,
                reset=False,
            ),
            chat_domain.DeltaEvent(
                conversation_id="conv-1",
                delta="🌍🌍🌍",
                timestamp_ms=_FIXED_TIME_MS,
                reset=False,
            ),
        ]

    def test_should_keep_stream_open_when_unpersisted_notice_arrives_mid_turn(
        self,
    ) -> None:
        scheduler = _ManualFlushScheduler()
        service, _, _, publisher, _ = _build_service(scheduler=scheduler)

        async def _scenario() -> None:
            await service.on_turn_started("conv-1", client_message_id="msg-1")
            await service.on_assistant_reply(
                "conv-1",
                "No home channel is set for Apollo.",
                reply_to_client_message_id=None,
                is_interim=False,
            )
            service.on_stream_delta("conv-1", "Hello ", turn_id="turn-1")
            await scheduler.run_delayed()
            service.on_stream_delta("conv-1", "world", turn_id="turn-1")
            await scheduler.run_delayed()

        asyncio.run(_scenario())

        assert [event.delta for event in publisher.deltas] == ["Hello ", "world"]

    def test_should_seal_stream_on_final_reply_and_drop_late_deltas(
        self,
    ) -> None:
        scheduler = _ManualFlushScheduler()
        service, _, _, publisher, _ = _build_service(scheduler=scheduler)

        async def _scenario() -> None:
            await service.on_turn_started("conv-1", client_message_id="msg-1")
            service.on_stream_delta("conv-1", "Checking...", turn_id="turn-1")
            await scheduler.run_delayed()

            await service.on_assistant_reply(
                "conv-1",
                "Checking...",
                reply_to_client_message_id="msg-1",
                is_interim=True,
            )
            service.on_stream_delta("conv-1", "\n\nFinal part", turn_id="turn-1")
            await scheduler.run_delayed()

            service.on_stream_delta("conv-1", " buffered tail", turn_id="turn-1")
            assert len(scheduler.delayed) == 1
            await service.on_assistant_reply(
                "conv-1",
                "Final part buffered tail",
                reply_to_client_message_id="msg-1",
                is_interim=False,
            )
            assert scheduler.delayed[0][2].cancelled is True
            assert service.snapshot_active_turns() == ()

            service.on_stream_delta("conv-1", "late after final", turn_id="turn-1")
            await service.on_turn_completed(
                "conv-1",
                chat_domain.TurnStatus.FINISHED,
                client_message_id="msg-1",
            )

            await service.on_turn_started("conv-1", client_message_id="msg-2")
            service.on_stream_delta("conv-1", "stale from turn 1", turn_id="turn-1")
            service.on_stream_delta("conv-1", "fresh turn 2", turn_id="turn-2")
            await scheduler.run_delayed()

        asyncio.run(_scenario())

        assert [event.delta for event in publisher.deltas] == [
            "Checking...",
            "\n\nFinal part",
            "fresh turn 2",
        ]

    def test_should_stop_active_turn_seal_deltas_and_report_stopped_status(
        self,
    ) -> None:
        scheduler = _ManualFlushScheduler()
        dispatcher = _RecordingDispatcher(stop_result=True)
        service, _, _, publisher, _ = _build_service(
            dispatcher=dispatcher,
            scheduler=scheduler,
        )

        async def _scenario() -> chat_domain.StopTurnResult:
            await service.on_turn_started("conv-1", client_message_id="msg-1")
            service.on_stream_delta("conv-1", "Draft...", turn_id="turn-1")
            result = await service.stop_turn(
                chat_domain.StopTurnRequest(conversation_id="conv-1"),
                sender=_DEFAULT_SENDER,
            )
            await scheduler.run_delayed()
            service.on_stream_delta("conv-1", "after stop", turn_id="turn-1")
            await service.on_turn_completed(
                "conv-1",
                chat_domain.TurnStatus.FINISHED,
                client_message_id="msg-1",
            )
            return result

        result = asyncio.run(_scenario())

        assert result == chat_domain.StopTurnResult(
            conversation_id="conv-1",
            stopped=True,
        )
        assert dispatcher.stopped == [("conv-1", _DEFAULT_SENDER)]
        assert publisher.deltas == []
        assert [turn.status for turn in publisher.turns] == [
            chat_domain.TurnStatus.STARTED,
            chat_domain.TurnStatus.STOPPED,
        ]

    def test_should_return_stopped_false_when_no_turn_is_active_and_validate_id(
        self,
    ) -> None:
        dispatcher = _RecordingDispatcher(stop_result=False)
        service, _, _, _, _ = _build_service(dispatcher=dispatcher)

        result = asyncio.run(
            service.stop_turn(
                chat_domain.StopTurnRequest(conversation_id="conv-idle"),
                sender=_DEFAULT_SENDER,
            ),
        )
        assert result == chat_domain.StopTurnResult(
            conversation_id="conv-idle",
            stopped=False,
        )

        with pytest.raises(chat_domain.InvalidChatParamsError):
            asyncio.run(
                service.stop_turn(
                    chat_domain.StopTurnRequest(conversation_id="inbox"),
                    sender=_DEFAULT_SENDER,
                ),
            )
