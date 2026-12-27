from __future__ import annotations

import dataclasses
import datetime as dt
import hashlib
from typing import TYPE_CHECKING

import pytest
from tests.chat import fakes, messages, stubs

from apollo_plugin.chat import activity, attachment_store, attachments, talk
from apollo_plugin.chat import domain as chat_domain
from apollo_plugin.live import call_context
from apollo_plugin.storage import sqlalchemy_db

if TYPE_CHECKING:
    import pathlib

    import sqlalchemy

_FIXED_TIME = dt.datetime(2026, 12, 11, 15, 30, 0, tzinfo=dt.UTC)
_FIXED_TIME_MS = round(_FIXED_TIME.timestamp() * 1000)
_DEFAULT_SENDER = chat_domain.AuthenticatedSender(
    device_id="dev-iphone",
    device_name="Jeph's iPhone",
)


class _ManualFlushScheduler(fakes.ManualScheduler):
    now = _FIXED_TIME

    async def run_delayed(self) -> None:
        pending = list(self.delayed)
        self.delayed.clear()
        for timer in pending:
            if not timer.cancelled:
                await timer.callback()


def _build_service(
    *,
    dedup_store: fakes.MemoryDedupStore | None = None,
    dispatcher: fakes.RecordingDispatcher | None = None,
    scheduler: _ManualFlushScheduler | None = None,
    delta_batch_config: chat_domain.DeltaBatchConfig | None = None,
    engine: sqlalchemy.Engine | None = None,
) -> tuple[
    chat_domain.ChatService,
    fakes.MemoryDedupStore,
    fakes.RecordingDispatcher,
    fakes.RecordingPublisher,
    messages.MemoryMessages,
]:
    store = dedup_store if dedup_store is not None else fakes.MemoryDedupStore()
    disp = dispatcher if dispatcher is not None else fakes.RecordingDispatcher()
    pub = fakes.RecordingPublisher()
    log = messages.MemoryMessages()
    flush_scheduler = scheduler if scheduler is not None else _ManualFlushScheduler()
    service = chat_domain.ChatService(
        dataclasses.replace(
            stubs.CHAT,
            dedup_store=store,
            dispatcher=disp,
            event_publisher=pub,
            messages=log,
            clock=lambda: flush_scheduler.now,
            flush_scheduler=flush_scheduler,
            attachment_store=(
                stubs.CHAT.attachment_store
                if engine is None
                else attachment_store.SqlAlchemyAttachmentStore(
                    engine, id_factory=lambda: "a" * 32
                )
            ),
        ),
        delta_batch_config=(
            delta_batch_config
            if delta_batch_config is not None
            else chat_domain.DeltaBatchConfig(reply_hold_chars=0)
        ),
    )
    return service, store, disp, pub, log


def _status(number: int, text: str) -> activity.ActivityStep:
    return activity.ActivityStep(
        f"status-t{_FIXED_TIME_MS}-{number}",
        activity.StepKind.STATUS,
        activity.StepStatus.COMPLETED,
        text=text,
    )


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
    async def test_should_keep_deferred_steers_pending_until_their_own_requests(
        self,
    ) -> None:
        scheduler = _ManualFlushScheduler()
        service, _, dispatcher, publisher, _ = _build_service(scheduler=scheduler)
        dispatcher.pending_kind = chat_domain.PendingKind.DEFERRED_STEER

        await service.on_turn_started("trip", client_message_id="first")
        await service.send_message(
            chat_domain.InboundChatMessage(
                "trip", "a", "/steer Direct", _DEFAULT_SENDER
            ),
        )
        await service.send_message(
            chat_domain.InboundChatMessage(
                "trip", "b", "/steer Direct", _DEFAULT_SENDER
            ),
        )
        await service.on_turn_completed(
            "trip", chat_domain.TurnStatus.FINISHED, client_message_id="first"
        )
        await service.on_turn_started("trip", client_message_id="a")
        assert [event.client_message_id for event in service.pending_messages()] == [
            "a",
            "b",
        ]
        service.on_guidance_injected("trip", (), turn_id="next")
        await scheduler.run_immediate()
        assert [event.client_message_id for event in service.pending_messages()] == [
            "b"
        ]
        await service.on_turn_completed(
            "trip", chat_domain.TurnStatus.FINISHED, client_message_id="a"
        )
        await service.on_turn_started("trip", client_message_id="b")
        service.on_guidance_injected("trip", (), turn_id="last")
        await scheduler.run_immediate()
        assert service.pending_messages() == ()
        assert [
            (event.client_message_id, event.content)
            for event in publisher.messages
            if event.pending_kind is None
        ] == [("a", "Direct"), ("b", "Direct")]

    async def test_should_recognize_an_inline_steer_drained_before_dispatch_returns(
        self,
    ) -> None:
        scheduler = _ManualFlushScheduler()
        service, _, _, publisher, _ = _build_service(scheduler=scheduler)

        await service.on_turn_started("trip", client_message_id="first")
        await service.send_message(
            chat_domain.InboundChatMessage(
                "trip", "inline", "Direct only", _DEFAULT_SENDER
            ),
        )
        await service.on_assistant_reply(
            "trip", "First", reply_to_client_message_id="first"
        )
        service.on_guidance_injected("trip", ("stale",), turn_id="old")
        service.on_guidance_injected("trip", ("inline",), turn_id="new")
        await scheduler.run_immediate()
        service.on_stream_delta("trip", "Second", turn_id="new")
        await scheduler.run_delayed()
        assert [event.client_message_id for event in publisher.turns] == [
            "first",
            "inline",
        ]
        assert [event.content for event in publisher.messages] == [
            "Direct only",
            "First",
        ]
        assert [event.delta for event in publisher.deltas] == ["Second"]

    async def test_should_stream_a_merged_follow_up_until_the_original_hook_closes(
        self,
    ) -> None:
        small_talk = talk.SpokenLine(call_context.Speaker.VOICE, "Sure?")
        spoken = talk.SpokenLine(
            call_context.Speaker.USER, "After noon", is_request=True
        )
        scheduler = _ManualFlushScheduler()
        service, _, dispatcher, publisher, _ = _build_service(scheduler=scheduler)
        dispatcher.pending_kind = chat_domain.PendingKind.STEERING

        await service.on_turn_started("trip", client_message_id="first")
        service.on_stream_delta("trip", "First", turn_id="original")
        await scheduler.run_delayed()
        await service.send_message(
            chat_domain.InboundChatMessage(
                "trip", "a", "/steer Direct only", _DEFAULT_SENDER
            ),
        )
        await service.send_message(
            chat_domain.InboundChatMessage(
                "trip",
                "b",
                "After noon",
                _DEFAULT_SENDER,
                spoken_lines=(small_talk, spoken),
            )
        )
        await service.on_assistant_reply(
            "trip", "First", reply_to_client_message_id="first"
        )
        service.on_guidance_injected("trip", ("a", "b"), turn_id="next")
        service.on_stream_delta("trip", "late", turn_id="original")
        service.on_tool_start(
            "trip",
            activity.ToolStartInput(
                tool_name="search", tool_call_id="lookup", turn_id="next"
            ),
        )
        await scheduler.run_immediate()
        service.on_stream_delta("trip", "Second", turn_id="next")
        await scheduler.run_delayed()
        service.on_guidance_injected("trip", ("a", "b"), turn_id="next")
        await scheduler.run_immediate()
        (snapshot,) = service.snapshot_active_turns()
        assert snapshot.client_message_id == "a"
        assert snapshot.accumulated_text == "Second"
        assert [step.tool_name for step in snapshot.steps] == ["search"]
        await service.on_turn_completed(
            "trip", chat_domain.TurnStatus.FINISHED, client_message_id="first"
        )
        assert [event.delta for event in publisher.deltas] == ["First", "Second"]
        assert [
            event.content for event in publisher.messages if event.pending_kind is None
        ] == ["First", "Direct only\nAfter noon"]
        assert publisher.messages[-1].merged_client_message_ids == ("b",)
        assert publisher.messages[-1].steering_lines == (1,)
        assert publisher.messages[-1].spoken_lines == (
            talk.SpokenLine(call_context.Speaker.USER, "Direct only", is_request=True),
            small_talk,
            spoken,
        )
        assert [
            (event.status, event.client_message_id) for event in publisher.turns
        ] == [
            (chat_domain.TurnStatus.STARTED, "first"),
            (chat_domain.TurnStatus.STARTED, "a"),
            (chat_domain.TurnStatus.FINISHED, "a"),
        ]
        assert not service.has_active_turn("trip")

    async def test_should_split_undelivered_steps_at_each_confirmed_steer(self) -> None:
        scheduler = _ManualFlushScheduler()
        service, _, dispatcher, publisher, log = _build_service(scheduler=scheduler)
        dispatcher.pending_kind = chat_domain.PendingKind.STEERING

        await service.on_turn_started("trip", client_message_id="original")
        service.on_interim_message("trip", "Checking")
        await service.send_message(
            chat_domain.InboundChatMessage(
                "trip", "a", "/steer Direct", _DEFAULT_SENDER
            ),
        )
        service.on_interim_message("trip", "Still checking")
        service.on_guidance_injected("trip", ("a",))
        service.on_interim_message("trip", "Filtering")
        service.on_guidance_injected("trip", ("a",))
        await service.send_message(
            chat_domain.InboundChatMessage("trip", "b", "/steer 東京", _DEFAULT_SENDER),
        )
        service.on_guidance_injected("trip", ("b",))
        service.on_interim_message("trip", "Booking")
        await scheduler.run_immediate()
        first, second, third, fourth = (item.step for item in publisher.steps)
        one, two = (item for item in publisher.messages if item.pending_kind is None)
        assert [(one.content, one.steps), (two.content, two.steps)] == [
            ("Direct", (first, second)),
            ("東京", (third,)),
        ]
        (snapshot,) = service.snapshot_active_turns()
        assert snapshot.guidance == (one, two)
        assert snapshot.steps == (fourth,)
        await service.on_assistant_reply(
            "trip", "Booked", reply_to_client_message_id="original"
        )
        assert [(item.content, item.steps) for item in log.events.values()] == [
            ("Direct", (first, second)),
            ("東京", (third,)),
            ("Booked", (fourth,)),
        ]

    async def test_should_keep_confirmed_guidance_when_stopped_before_delivery(
        self,
    ) -> None:
        scheduler = _ManualFlushScheduler()
        service, _, dispatcher, publisher, _ = _build_service(scheduler=scheduler)
        dispatcher.pending_kind = chat_domain.PendingKind.STEERING

        await service.on_turn_started("trip", client_message_id="original")
        service.on_interim_message("trip", "Checking")
        await service.send_message(
            chat_domain.InboundChatMessage(
                "trip", "a", "/steer Direct", _DEFAULT_SENDER
            ),
        )
        service.on_guidance_injected("trip", ("a",))
        await service.stop_turn("trip", sender=_DEFAULT_SENDER)
        await service.on_turn_completed("trip", chat_domain.TurnStatus.STOPPED)
        await scheduler.run_immediate()
        (confirmed,) = (
            event for event in publisher.messages if event.pending_kind is None
        )
        assert confirmed.content == "Direct"
        assert confirmed.steps is not None
        assert [step.text for step in confirmed.steps] == ["Checking"]
        assert publisher.timeline[-2:] == [confirmed, publisher.turns[-1]]

    async def test_should_report_unconfirmed_guidance_without_resending_it(
        self,
    ) -> None:
        service, _, dispatcher, publisher, _ = _build_service()
        dispatcher.pending_kind = chat_domain.PendingKind.STEERING

        await service.on_turn_started("trip", client_message_id="first")
        await service.send_message(
            chat_domain.InboundChatMessage("trip", "a", "Direct only", _DEFAULT_SENDER),
        )
        await service.on_turn_completed(
            "trip", chat_domain.TurnStatus.FINISHED, client_message_id="first"
        )
        assert publisher.turns[-1].status is chat_domain.TurnStatus.FAILED
        assert publisher.turns[-1].client_message_id == "a"
        assert publisher.messages[-1].content == "Direct only"
        assert publisher.messages[-1].pending_kind is None
        assert len(dispatcher.dispatched) == 1

    async def test_should_publish_steering_only_once_when_injected_even_after_a_retry(
        self,
    ) -> None:
        scheduler = _ManualFlushScheduler()
        service, _, dispatcher, publisher, _ = _build_service(scheduler=scheduler)
        dispatcher.pending_kind = chat_domain.PendingKind.STEERING
        request = chat_domain.InboundChatMessage(
            "travel", "guide", "Direct only", _DEFAULT_SENDER
        )

        await service.on_turn_started("travel", client_message_id="original")
        await service.send_message(request)
        retry = await service.send_message(request)
        assert retry.pending
        assert retry.deduplicated
        assert publisher.messages == list(service.pending_messages())
        assert [event.pending_kind for event in publisher.messages] == [
            chat_domain.PendingKind.STEERING
        ]
        assert not await service.cancel_queued(
            "travel", "guide", sender=_DEFAULT_SENDER
        )
        service.on_guidance_injected("travel", ("guide",))
        service.on_guidance_injected("travel", ("guide",))
        await scheduler.run_immediate()
        assert service.pending_messages() == ()
        assert [
            (event.content, event.pending_kind) for event in publisher.messages
        ] == [("Direct only", chat_domain.PendingKind.STEERING), ("Direct only", None)]

    async def test_should_dispatch_new_message_record_dedup_and_emit_user_event(
        self,
    ) -> None:
        service, store, dispatcher, publisher, _ = _build_service()

        result = await service.send_message(
            chat_domain.InboundChatMessage(
                conversation_id="conv-01",
                client_message_id="msg-01",
                text="Hello Hermes! 🚀",
                sender=_DEFAULT_SENDER,
            ),
        )

        assert result == chat_domain.SendMessageResult(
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
                message_id=1,
                client_message_id="msg-01",
            ),
        ]

    async def test_should_deduplicate_retried_client_message_id_without_redispatching(
        self,
    ) -> None:
        service, _, dispatcher, publisher, _ = _build_service()
        request = chat_domain.InboundChatMessage(
            conversation_id="conv-01",
            client_message_id="msg-dup-1",
            text="Send once",
            sender=_DEFAULT_SENDER,
        )

        first = await service.send_message(request)
        second = await service.send_message(request)

        assert first == chat_domain.SendMessageResult(
            deduplicated=False,
        )
        assert second == chat_domain.SendMessageResult(
            deduplicated=True,
        )
        assert len(dispatcher.dispatched) == 1
        assert len(publisher.messages) == 1

    async def test_should_rollback_dedup_record_when_dispatch_fails_so_retry_succeeds(
        self,
    ) -> None:
        dispatcher = fakes.RecordingDispatcher(
            error=chat_domain.GatewayUnavailableError("offline"),
        )
        service, store, _, publisher, _ = _build_service(dispatcher=dispatcher)
        request = chat_domain.InboundChatMessage(
            conversation_id="conv-01",
            client_message_id="msg-retry-1",
            text="Try again later",
            sender=_DEFAULT_SENDER,
        )

        with pytest.raises(chat_domain.GatewayUnavailableError):
            await service.send_message(request)

        assert "msg-retry-1" not in store.rows
        assert publisher.messages == []

        dispatcher.error = None
        retried = await service.send_message(request)

        assert retried == chat_domain.SendMessageResult(
            deduplicated=False,
        )
        assert len(dispatcher.dispatched) == 1

    async def test_should_prune_expired_dedup_records_before_checking(self) -> None:
        store = fakes.MemoryDedupStore()
        old_time = (
            _FIXED_TIME
            - chat_domain.DEFAULT_DEDUP_RETENTION
            - dt.timedelta(
                seconds=1,
            )
        )
        store.try_record("msg-expired", old_time)
        service, _, dispatcher, _, _ = _build_service(dedup_store=store)

        result = await service.send_message(
            chat_domain.InboundChatMessage(
                conversation_id="conv-01",
                client_message_id="msg-expired",
                text="Fresh send after retention window",
                sender=_DEFAULT_SENDER,
            ),
        )

        assert result.deduplicated is False
        assert len(dispatcher.dispatched) == 1

    async def test_should_emit_persisted_user_and_assistant_message_ids_for_turn(
        self,
    ) -> None:
        service, _, _, publisher, log = _build_service()

        await service.send_message(
            chat_domain.InboundChatMessage(
                "conv-01", "msg-1", "What is 2+2?", _DEFAULT_SENDER
            ),
        )
        await service.on_turn_started("conv-01", client_message_id="msg-1")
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
        returned_id = sent_id

        assert returned_id == "2"
        assert list(log.events.values()) == publisher.messages
        assert publisher.turns == [
            chat_domain.TurnEvent(
                conversation_id="conv-01",
                status=chat_domain.TurnStatus.STARTED,
                client_message_id="msg-1",
            ),
            chat_domain.TurnEvent(
                conversation_id="conv-01",
                status=chat_domain.TurnStatus.FINISHED,
                client_message_id="msg-1",
            ),
        ]
        assert publisher.messages == [
            chat_domain.ChatMessageEvent(
                conversation_id="conv-01",
                role=chat_domain.MessageRole.USER,
                content="What is 2+2?",
                timestamp_ms=_FIXED_TIME_MS,
                message_id=1,
                client_message_id="msg-1",
            ),
            chat_domain.ChatMessageEvent(
                conversation_id="conv-01",
                role=chat_domain.MessageRole.ASSISTANT,
                content="4",
                timestamp_ms=_FIXED_TIME_MS,
                message_id=2,
                client_message_id=None,
                steps=(),
            ),
        ]

    async def test_should_save_statuses_with_the_activity_of_their_turn(self) -> None:
        scheduler = _ManualFlushScheduler()
        service, _, _, publisher, log = _build_service(scheduler=scheduler)

        await service.on_turn_started("chat", client_message_id="ask")
        await service.on_status("chat", "💭 Hindsight — recalled 3 memories\n")
        service.on_tool_start(
            "chat", activity.ToolStartInput("terminal", tool_call_id="call")
        )
        await service.on_status("chat", "⚠️ Model fallback: 東京 → gpt")
        service.on_tool_finish(
            "chat", activity.ToolFinishInput("terminal", 5, tool_call_id="call")
        )
        await scheduler.run_immediate()
        live = [event.step for event in publisher.steps]
        await service.on_assistant_reply(
            "chat", "Done", reply_to_client_message_id="ask"
        )

        recalled = _status(1, "💭 Hindsight — recalled 3 memories")
        fallback = _status(2, "⚠️ Model fallback: 東京 → gpt")
        running = activity.ActivityStep(
            "call",
            activity.StepKind.TOOL,
            activity.StepStatus.RUNNING,
            tool_name="terminal",
        )
        finished = dataclasses.replace(
            running, status=activity.StepStatus.COMPLETED, duration_ms=5
        )
        assert live == [recalled, running, fallback, finished]
        assert publisher.messages == list(log.events.values())
        assert [(event.content, event.steps) for event in publisher.messages] == [
            ("Done", (recalled, finished, fallback))
        ]

    async def test_should_show_a_status_without_saving_it_outside_of_a_turn(
        self,
    ) -> None:
        service, _, _, publisher, log = _build_service()

        await service.on_status("chat", "🌐 Network back")
        await service.on_turn_started("chat", client_message_id="ask")
        await service.on_assistant_reply(
            "chat", "Done", reply_to_client_message_id="ask"
        )
        await service.on_status("chat", "Session is free")

        assert [
            (event.message_id, event.content, [step.text for step in event.steps or ()])
            for event in publisher.messages
        ] == [
            (None, "", ["🌐 Network back"]),
            (1, "Done", []),
            (None, "", ["Session is free"]),
        ]
        assert list(log.events.values()) == [publisher.messages[1]]

    async def test_should_drop_a_status_after_the_user_stopped_the_turn(self) -> None:
        service, _, _, publisher, _ = _build_service()
        await service.on_turn_started("chat", client_message_id="ask")
        await service.stop_turn("chat", sender=_DEFAULT_SENDER)

        await service.on_status("chat", "⏳ Retrying")

        assert publisher.messages == []
        assert publisher.steps == []

    async def test_should_save_an_immediate_command_reply_after_its_submission(
        self,
    ) -> None:
        class CommandDispatcher(fakes.RecordingDispatcher):
            async def dispatch_message(
                self, message: chat_domain.InboundChatMessage
            ) -> chat_domain.PendingKind | None:
                await service.on_assistant_reply(
                    message.conversation_id,
                    "Available commands",
                    reply_to_client_message_id=message.client_message_id,
                )
                return None

        service, _, _, publisher, log = _build_service(dispatcher=CommandDispatcher())
        await service.send_message(
            chat_domain.InboundChatMessage("trip", "id", "/help", _DEFAULT_SENDER),
        )
        assert [(event.content, event.message_id) for event in publisher.messages] == [
            ("/help", 1),
            ("Available commands", 2),
        ]
        assert list(log.events.values()) == publisher.messages


class TestChatServiceStreamingAndStop:
    async def test_should_keep_streaming_when_the_previous_turn_finishes_late(
        self,
    ) -> None:
        scheduler = _ManualFlushScheduler()
        service, _, _, publisher, _ = _build_service(scheduler=scheduler)

        await service.on_turn_started("chat", client_message_id="first")
        await service.on_turn_started("chat", client_message_id="queued")
        await service.on_turn_completed(
            "chat", chat_domain.TurnStatus.FINISHED, client_message_id="first"
        )
        service.on_stream_delta("chat", "Second answer")
        await scheduler.run_delayed()
        assert publisher.turns[-1].status is chat_domain.TurnStatus.STARTED
        assert service.snapshot_active_turns() == (
            chat_domain.ActiveTurnSnapshot("chat", "queued", "Second answer"),
        )

    async def test_should_deliver_multiple_files_on_the_same_persisted_assistant_reply(
        self, tmp_path: pathlib.Path
    ) -> None:
        engine = sqlalchemy_db.create_sqlite_engine(tmp_path / "media.db")
        sqlalchemy_db.initialize_schema(engine, now_ms=lambda: 0)
        ids = iter(["a" * 32, "b" * 32])
        publisher = fakes.RecordingPublisher()
        log = messages.MemoryMessages()
        service = chat_domain.ChatService(
            dataclasses.replace(
                stubs.CHAT,
                dedup_store=fakes.MemoryDedupStore(),
                dispatcher=fakes.RecordingDispatcher(),
                event_publisher=publisher,
                messages=log,
                clock=lambda: _FIXED_TIME,
                flush_scheduler=_ManualFlushScheduler(),
                attachment_store=attachment_store.SqlAlchemyAttachmentStore(
                    engine, id_factory=ids.__next__
                ),
            )
        )
        try:
            await service.on_turn_started("thread", client_message_id="question")
            await service.on_assistant_reply(
                "thread", "Ready", reply_to_client_message_id="question"
            )
            await service.on_assistant_attachment(
                "thread",
                attachments.Upload("a.txt", "text/plain", b"1"),
                caption="",
            )
            await service.on_assistant_attachment(
                "thread",
                attachments.Upload("b.txt", "text/plain", b"22"),
                caption="",
            )
            assert publisher.messages[-1] == chat_domain.ChatMessageEvent(
                conversation_id="thread",
                role=chat_domain.MessageRole.ASSISTANT,
                content="Ready",
                timestamp_ms=_FIXED_TIME_MS,
                message_id=1,
                steps=(),
                attachments=(
                    attachments.Attachment("a" * 32, "a.txt", "text/plain", 1),
                    attachments.Attachment("b" * 32, "b.txt", "text/plain", 2),
                ),
                is_update=True,
            )
            chunk = await service.download_attachment("b" * 32, offset=0)
            assert chunk == attachments.Chunk(b"22", hashlib.sha256(b"22").hexdigest())
        finally:
            service.close()
            engine.dispose()

    async def test_should_keep_split_media_directives_out_of_streams_and_catchup(
        self,
    ) -> None:
        scheduler = _ManualFlushScheduler()
        service, _, _, publisher, _ = _build_service(scheduler=scheduler)
        await service.on_turn_started("chat")
        service.on_stream_delta("chat", "Ready\nMED")
        await scheduler.run_delayed()
        service.on_stream_delta("chat", "IA:/private")
        service.on_stream_delta("chat", "/results.pdf")
        await scheduler.run_delayed()
        assert [event.delta for event in publisher.deltas] == ["Ready\n"]
        assert service.snapshot_active_turns()[0].accumulated_text == "Ready\n"

    async def test_should_only_wait_for_the_rest_of_the_batch_interval_between_sends(
        self,
    ) -> None:
        scheduler = _ManualFlushScheduler()
        service, _, _, publisher, _ = _build_service(
            scheduler=scheduler,
            delta_batch_config=chat_domain.DeltaBatchConfig(
                interval=dt.timedelta(milliseconds=40),
                reply_hold_chars=0,
            ),
        )
        await service.on_turn_started("chat")
        service.on_stream_delta("chat", "First")
        assert scheduler.delayed[0].delay == 0
        await scheduler.run_delayed()

        scheduler.now += dt.timedelta(milliseconds=25)
        service.on_stream_delta("chat", " sec")
        service.on_stream_delta("chat", "ond")
        assert scheduler.delayed[0].delay == 0.015
        scheduler.now += dt.timedelta(milliseconds=15)
        await scheduler.run_delayed()

        scheduler.now += dt.timedelta(seconds=1)
        service.on_stream_delta("chat", " third")
        assert scheduler.delayed[0].delay == 0
        await scheduler.run_delayed()
        assert [item.delta for item in publisher.deltas] == [
            "First",
            " second",
            " third",
        ]

    async def test_should_batch_small_deltas_and_flush_immediately_at_byte_threshold(
        self,
    ) -> None:
        scheduler = _ManualFlushScheduler()
        service, _, _, publisher, _ = _build_service(
            scheduler=scheduler,
            delta_batch_config=chat_domain.DeltaBatchConfig(
                interval=dt.timedelta(milliseconds=50),
                max_bytes=12,
                reply_hold_chars=0,
            ),
        )

        await service.on_turn_started("conv-1", client_message_id="msg-1")
        service.on_stream_delta("conv-1", "Hel", turn_id="turn-1")
        service.on_stream_delta("conv-1", "lo ", turn_id="turn-1")
        assert publisher.deltas == []
        assert len(scheduler.delayed) == 1

        await scheduler.run_delayed()
        snapshot = service.snapshot_active_turns()

        service.on_stream_delta("conv-1", "🌍🌍🌍", turn_id="turn-1")
        assert len(scheduler.immediate) == 1
        await scheduler.run_immediate()
        mid_snapshot = snapshot

        assert mid_snapshot == (
            chat_domain.ActiveTurnSnapshot(
                conversation_id="conv-1",
                client_message_id="msg-1",
                accumulated_text="Hello ",
            ),
        )
        assert publisher.deltas == [
            chat_domain.DeltaEvent(
                conversation_id="conv-1",
                delta="Hello ",
                reset=False,
            ),
            chat_domain.DeltaEvent(
                conversation_id="conv-1",
                delta="🌍🌍🌍",
                reset=False,
            ),
        ]

    async def test_should_keep_stream_open_when_unpersisted_notice_arrives_mid_turn(
        self,
    ) -> None:
        scheduler = _ManualFlushScheduler()
        service, _, _, publisher, _ = _build_service(scheduler=scheduler)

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

        assert [event.delta for event in publisher.deltas] == ["Hello ", "world"]

    async def test_should_seal_stream_on_final_reply_and_drop_late_deltas(
        self,
    ) -> None:
        scheduler = _ManualFlushScheduler()
        service, _, _, publisher, _ = _build_service(scheduler=scheduler)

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
        assert scheduler.delayed[0].cancelled is True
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

        assert [event.delta for event in publisher.deltas] == [
            "Checking...",
            "\n\nFinal part",
            "fresh turn 2",
        ]

    async def test_should_stop_active_turn_seal_deltas_and_report_stopped_status(
        self,
    ) -> None:
        scheduler = _ManualFlushScheduler()
        dispatcher = fakes.RecordingDispatcher(stop_result=True)
        service, _, _, publisher, _ = _build_service(
            dispatcher=dispatcher,
            scheduler=scheduler,
        )

        await service.on_turn_started("conv-1", client_message_id="msg-1")
        service.on_stream_delta("conv-1", "Draft...", turn_id="turn-1")
        result = await service.stop_turn(
            "conv-1",
            sender=_DEFAULT_SENDER,
        )
        await scheduler.run_delayed()
        service.on_stream_delta("conv-1", "after stop", turn_id="turn-1")
        await service.on_turn_completed(
            "conv-1",
            chat_domain.TurnStatus.FINISHED,
            client_message_id="msg-1",
        )

        assert result
        assert dispatcher.stopped == [("conv-1", _DEFAULT_SENDER)]
        assert publisher.deltas == []
        assert [turn.status for turn in publisher.turns] == [
            chat_domain.TurnStatus.STARTED,
            chat_domain.TurnStatus.STOPPED,
        ]

    async def test_should_return_stopped_false_when_no_turn_is_active_and_validate_id(
        self,
    ) -> None:
        dispatcher = fakes.RecordingDispatcher(stop_result=False)
        service, _, _, _, _ = _build_service(dispatcher=dispatcher)

        result = await service.stop_turn(
            "conv-idle",
            sender=_DEFAULT_SENDER,
        )
        assert not result

        with pytest.raises(chat_domain.InvalidChatParamsError):
            await service.stop_turn(
                "inbox",
                sender=_DEFAULT_SENDER,
            )


_FOUND_TRAINS = activity.ToolFinishInput(
    tool_name="web_search",
    tool_call_id="trains",
    arguments='{"query":"trains"}',
    result="9:40 to 東京",
    duration_ms=1200,
    failed=False,
    error=None,
    turn_id="turn",
)


def _run_script_with_tools(
    service: chat_domain.ChatService, conversation_id: str
) -> None:
    service.on_tool_start(
        conversation_id,
        activity.ToolStartInput(
            tool_name="execute_code", tool_call_id="script", turn_id="turn"
        ),
    )
    for tool_name, arguments in (
        ("web_extract", '{"urls":["https://a.example"]}'),
        ("terminal", '{"command":"date"}'),
        ("web_extract", '{"urls":["https://b.example"]}'),
    ):
        service.on_tool_start(
            conversation_id,
            activity.ToolStartInput(
                tool_name=tool_name, arguments=arguments, turn_id="turn"
            ),
        )


class TestUnfinishedReplies:
    async def test_should_not_save_a_stopped_turn_that_only_had_a_status(self) -> None:
        service, _, _, publisher, log = _build_service()

        await service.on_turn_started("trip", client_message_id="ask")
        await service.on_status("trip", "💭 Recalled 3 memories")
        await service.stop_turn("trip", sender=_DEFAULT_SENDER)
        await service.on_turn_completed("trip", chat_domain.TurnStatus.FINISHED)

        assert publisher.messages == []
        assert log.events == {}

    async def test_should_keep_the_text_and_activity_of_a_stopped_reply(self) -> None:
        scheduler = _ManualFlushScheduler()
        service, _, _, publisher, log = _build_service(scheduler=scheduler)

        await service.on_turn_started("trip", client_message_id="ask")
        service.on_interim_message("trip", "Checking")
        service.on_stream_delta("trip", "Take the 9:40 ")
        await scheduler.run_delayed()
        service.on_stream_delta("trip", "train to 東京")
        await service.stop_turn("trip", sender=_DEFAULT_SENDER)
        await service.on_turn_completed("trip", chat_domain.TurnStatus.FINISHED)

        (kept,) = log.events.values()
        assert kept.steps is not None
        assert [step.text for step in kept.steps] == ["Checking"]
        assert kept == chat_domain.ChatMessageEvent(
            "trip",
            chat_domain.MessageRole.ASSISTANT,
            "Take the 9:40 train to 東京",
            kept.timestamp_ms,
            message_id=1,
            is_unfinished=True,
            steps=kept.steps,
        )
        assert publisher.timeline[-2:] == [kept, publisher.turns[-1]]

    async def test_should_keep_the_activity_when_stopped_before_any_text(self) -> None:
        service, _, _, _, log = _build_service()

        await service.on_turn_started("trip", client_message_id="ask")
        service.on_tool_start(
            "trip", activity.ToolStartInput(tool_name="terminal", tool_call_id="call")
        )
        await service.stop_turn("trip", sender=_DEFAULT_SENDER)
        await service.on_turn_completed("trip", chat_domain.TurnStatus.STOPPED)

        (kept,) = log.events.values()
        assert kept.content == ""
        assert kept.steps == (
            activity.ActivityStep(
                "call",
                activity.StepKind.TOOL,
                activity.StepStatus.FAILED,
                tool_name="terminal",
                error=chat_domain.STOPPED_STEP_ERROR,
            ),
        )

    @pytest.mark.parametrize("ends_first", [False, True])
    async def test_should_tell_which_tools_still_finished_after_a_stop(
        self, *, ends_first: bool
    ) -> None:
        scheduler = _ManualFlushScheduler()
        service, _, _, publisher, log = _build_service(scheduler=scheduler)

        await service.on_turn_started("trip", client_message_id="ask")
        for call in ("trains", "buses"):
            service.on_tool_start(
                "trip",
                activity.ToolStartInput(
                    tool_name="web_search", tool_call_id=call, turn_id="turn"
                ),
            )
        await service.stop_turn("trip", sender=_DEFAULT_SENDER)
        if ends_first:
            await service.on_turn_completed("trip", chat_domain.TurnStatus.STOPPED)
        service.on_tool_finish("trip", _FOUND_TRAINS)
        if not ends_first:
            await service.on_turn_completed("trip", chat_domain.TurnStatus.STOPPED)
        await scheduler.run_immediate()

        (kept,) = log.events.values()
        assert publisher.messages[-1] == kept
        assert kept.steps == (
            activity.ActivityStep(
                "trains",
                activity.StepKind.TOOL,
                activity.StepStatus.COMPLETED,
                duration_ms=1200,
                tool_name="web_search",
                arguments='{"query":"trains"}',
                result="9:40 to 東京",
            ),
            activity.ActivityStep(
                "buses",
                activity.StepKind.TOOL,
                activity.StepStatus.FAILED,
                tool_name="web_search",
                error=chat_domain.STOPPED_STEP_ERROR,
            ),
        )

    async def test_should_correct_the_tools_of_a_script_that_reports_after_a_stop(
        self,
    ) -> None:
        scheduler = _ManualFlushScheduler()
        service, _, _, publisher, log = _build_service(scheduler=scheduler)

        await service.on_turn_started("news", client_message_id="ask")
        _run_script_with_tools(service, "news")
        await service.stop_turn("news", sender=_DEFAULT_SENDER)
        await service.on_turn_completed("news", chat_domain.TurnStatus.STOPPED)
        service.on_tool_finish(
            "news",
            activity.ToolFinishInput(
                tool_name="execute_code",
                tool_call_id="script",
                duration_ms=900,
                failed=True,
                error="Interrupted",
                turn_id="turn",
                script_tools_finished=2,
            ),
        )
        await scheduler.run_immediate()

        (kept,) = log.events.values()
        assert publisher.messages[-1] == kept
        assert kept.steps is not None
        assert [(step.step_id, step.status, step.error) for step in kept.steps] == [
            ("script", activity.StepStatus.FAILED, "Interrupted"),
            ("tool-turn-1", activity.StepStatus.COMPLETED, None),
            ("tool-turn-2", activity.StepStatus.COMPLETED, None),
            (
                "tool-turn-3",
                activity.StepStatus.FAILED,
                chat_domain.STOPPED_STEP_ERROR,
            ),
        ]

    async def test_should_not_miss_a_result_that_arrives_while_the_stop_is_sent(
        self,
    ) -> None:
        scheduler = _ManualFlushScheduler()
        service, _, _, publisher, log = _build_service(scheduler=scheduler)

        await service.on_turn_started("trip", client_message_id="ask")
        service.on_tool_start(
            "trip",
            activity.ToolStartInput(
                tool_name="web_search", tool_call_id="trains", turn_id="turn"
            ),
        )
        await service.stop_turn("trip", sender=_DEFAULT_SENDER)
        publisher.on_message = lambda: service.on_tool_finish("trip", _FOUND_TRAINS)
        await service.on_turn_completed("trip", chat_domain.TurnStatus.STOPPED)
        await scheduler.run_immediate()

        (kept,) = log.events.values()
        assert kept.steps is not None
        assert [step.result for step in kept.steps] == ["9:40 to 東京"]

    async def test_should_not_disturb_the_next_turn_with_a_late_result(self) -> None:
        scheduler = _ManualFlushScheduler()
        service, _, _, publisher, log = _build_service(scheduler=scheduler)

        await service.on_turn_started("trip", client_message_id="ask")
        service.on_tool_start(
            "trip",
            activity.ToolStartInput(
                tool_name="web_search", tool_call_id="trains", turn_id="turn"
            ),
        )
        await service.stop_turn("trip", sender=_DEFAULT_SENDER)
        await service.on_turn_completed("trip", chat_domain.TurnStatus.STOPPED)
        await service.on_turn_started("trip", client_message_id="next")
        sent = list(publisher.timeline)
        service.on_tool_finish("trip", _FOUND_TRAINS)
        await scheduler.run_immediate()

        assert publisher.timeline == sent
        (kept,) = log.events.values()
        assert kept.steps is not None
        assert [step.result for step in kept.steps] == ["9:40 to 東京"]

    async def test_should_ignore_a_late_result_in_a_deleted_chat(
        self, engine: sqlalchemy.Engine
    ) -> None:
        scheduler = _ManualFlushScheduler()
        service, _, _, publisher, _ = _build_service(scheduler=scheduler, engine=engine)

        await service.on_turn_started("trip", client_message_id="ask")
        service.on_tool_start(
            "trip",
            activity.ToolStartInput(
                tool_name="web_search", tool_call_id="trains", turn_id="turn"
            ),
        )
        await service.stop_turn("trip", sender=_DEFAULT_SENDER)
        await service.on_turn_completed("trip", chat_domain.TurnStatus.STOPPED)
        service.on_tool_finish("trip", _FOUND_TRAINS)
        service.clear_conversation_state("trip")
        sent = list(publisher.timeline)
        await scheduler.run_immediate()

        assert publisher.timeline == sent

    async def test_should_keep_nothing_when_stopped_before_hermes_did_anything(
        self,
    ) -> None:
        service, _, _, _, log = _build_service()

        await service.on_turn_started("trip", client_message_id="ask")
        await service.stop_turn("trip", sender=_DEFAULT_SENDER)
        await service.on_turn_completed("trip", chat_domain.TurnStatus.STOPPED)

        assert log.events == {}

    async def test_should_only_keep_the_retry_of_a_broken_stream(self) -> None:
        service, _, _, _, log = _build_service()

        await service.on_turn_started("trip", client_message_id="ask")
        service.on_stream_delta("trip", "Broken attempt")
        service.on_stream_end("trip", finished=False, error="reset", iteration=1)
        service.on_stream_delta("trip", "Second attempt")
        await service.stop_turn("trip", sender=_DEFAULT_SENDER)
        await service.on_turn_completed("trip", chat_domain.TurnStatus.STOPPED)

        assert [event.content for event in log.events.values()] == ["Second attempt"]

    async def test_should_come_before_the_message_whose_turn_replaces_it(self) -> None:
        service, _, dispatcher, _, log = _build_service()
        dispatcher.pending_kind = chat_domain.PendingKind.QUEUED

        await service.on_turn_started("trip", client_message_id="ask")
        service.on_stream_delta("trip", "Take the")
        await service.send_message(
            chat_domain.InboundChatMessage("trip", "next", "By bus", _DEFAULT_SENDER)
        )
        await service.on_turn_started("trip", client_message_id="next")

        assert [event.content for event in log.events.values()] == [
            "Take the",
            "By bus",
        ]

    async def test_should_not_repeat_a_reply_that_hermes_delivered(self) -> None:
        service, _, _, _, log = _build_service()

        await service.on_turn_started("trip", client_message_id="ask")
        service.on_stream_delta("trip", "Take the 9:40")
        await service.on_assistant_reply(
            "trip", "Take the 9:40", reply_to_client_message_id="ask"
        )
        await service.on_turn_started("trip", client_message_id="next")
        await service.on_turn_completed("trip", chat_domain.TurnStatus.STOPPED)

        assert [event.content for event in log.events.values()] == ["Take the 9:40"]

    async def test_should_not_repeat_an_answer_to_the_message_that_interrupted(
        self,
    ) -> None:
        service, _, dispatcher, _, log = _build_service()
        dispatcher.pending_kind = chat_domain.PendingKind.STEERING

        await service.on_turn_started("trip", client_message_id="ask")
        service.on_stream_delta("trip", "Take the")
        await service.send_message(
            chat_domain.InboundChatMessage("trip", "bus", "By bus", _DEFAULT_SENDER)
        )
        service.on_guidance_injected("trip", ("bus",))
        service.on_stream_delta("trip", "Take bus 12")
        await service.on_assistant_reply(
            "trip", "Take bus 12", reply_to_client_message_id="bus"
        )
        await service.stop_turn("trip", sender=_DEFAULT_SENDER)
        await service.on_turn_completed("trip", chat_domain.TurnStatus.FINISHED)

        assert [event.content for event in log.events.values()] == [
            "Take the",
            "By bus",
            "Take bus 12",
        ]


class TestChatServiceTurnFailure:
    async def test_should_emit_failed_turn_alongside_hermes_failure_text_on_api_error(
        self,
    ) -> None:
        service, _, _, publisher, _ = _build_service()
        failure_text = (
            "⚠️ The model call failed (HTTP 500). Your request was not processed. "
            "Send it again if you still want me to carry it out."
        )

        await service.send_message(
            chat_domain.InboundChatMessage(
                "conv-fail", "msg-1", "hello", _DEFAULT_SENDER
            ),
        )
        await service.on_turn_started("conv-fail", client_message_id="msg-1")
        service.on_api_request_error(
            "conv-fail",
            chat_domain.TurnFailure(
                source=chat_domain.TurnFailureSource.API_REQUEST_ERROR,
                message="Error code: 500 - Internal Server Error",
                turn_id="turn-1",
                api_call_count=1,
            ),
        )
        await service.on_assistant_reply(
            "conv-fail",
            failure_text,
            reply_to_client_message_id="msg-1",
        )
        await service.on_turn_completed(
            "conv-fail",
            chat_domain.TurnStatus.FINISHED,
            client_message_id="msg-1",
        )

        assert publisher.messages == [
            chat_domain.ChatMessageEvent(
                conversation_id="conv-fail",
                role=chat_domain.MessageRole.USER,
                content="hello",
                timestamp_ms=_FIXED_TIME_MS,
                message_id=1,
                client_message_id="msg-1",
            ),
            chat_domain.ChatMessageEvent(
                conversation_id="conv-fail",
                role=chat_domain.MessageRole.ASSISTANT,
                content=failure_text,
                timestamp_ms=_FIXED_TIME_MS,
                message_id=2,
                client_message_id=None,
                steps=(),
                is_failure=True,
            ),
        ]
        assert publisher.turns == [
            chat_domain.TurnEvent(
                conversation_id="conv-fail",
                status=chat_domain.TurnStatus.STARTED,
                client_message_id="msg-1",
            ),
            chat_domain.TurnEvent(
                conversation_id="conv-fail",
                status=chat_domain.TurnStatus.FAILED,
                client_message_id="msg-1",
                error="Error code: 500 - Internal Server Error",
            ),
        ]

    async def test_should_fail_turn_from_stream_end_error_and_prefer_api_error_detail(
        self,
    ) -> None:
        service, _, _, publisher, _ = _build_service()

        await service.on_turn_started("conv-1", client_message_id="msg-1")
        service.on_stream_end(
            "conv-1",
            finished=False,
            error="   ",
            turn_id="turn-1",
            iteration=1,
        )
        await service.on_turn_completed(
            "conv-1",
            chat_domain.TurnStatus.FINISHED,
            client_message_id="msg-1",
        )

        await service.on_turn_started("conv-1", client_message_id="msg-2")
        service.on_api_request_error(
            "conv-1",
            chat_domain.TurnFailure(
                source=chat_domain.TurnFailureSource.API_REQUEST_ERROR,
                message="HTTP 502: Bad Gateway",
                turn_id="turn-2",
                api_call_count=1,
            ),
        )
        service.on_stream_end(
            "conv-1",
            finished=False,
            error="generic stream drop",
            turn_id="turn-2",
            iteration=1,
        )
        await service.on_turn_completed(
            "conv-1",
            chat_domain.TurnStatus.FINISHED,
            client_message_id="msg-2",
        )

        assert publisher.turns[1] == chat_domain.TurnEvent(
            conversation_id="conv-1",
            status=chat_domain.TurnStatus.FAILED,
            client_message_id="msg-1",
            error=chat_domain.DEFAULT_STREAM_ERROR_MESSAGE,
        )
        assert publisher.turns[3] == chat_domain.TurnEvent(
            conversation_id="conv-1",
            status=chat_domain.TurnStatus.FAILED,
            client_message_id="msg-2",
            error="HTTP 502: Bad Gateway",
        )

    async def test_should_clear_transient_failure_and_reset_stream_when_retry_succeeds(
        self,
    ) -> None:
        scheduler = _ManualFlushScheduler()
        service, _, _, publisher, _ = _build_service(scheduler=scheduler)

        await service.on_turn_started("conv-retry", client_message_id="msg-1")
        service.on_stream_delta("conv-retry", "Partial ", turn_id="turn-1")
        await scheduler.run_delayed()
        service.on_stream_delta("conv-retry", "buffered", turn_id="turn-1")

        service.on_api_request_error(
            "conv-retry",
            chat_domain.TurnFailure(
                source=chat_domain.TurnFailureSource.API_REQUEST_ERROR,
                message="HTTP 503: transient outage",
                turn_id="turn-1",
                api_call_count=1,
            ),
        )
        service.on_stream_end(
            "conv-retry",
            finished=False,
            error="connection reset",
            turn_id="turn-1",
            iteration=1,
        )
        mid_snapshot = service.snapshot_active_turns()

        service.on_stream_delta("conv-retry", "Clean retry", turn_id="turn-1")
        await scheduler.run_delayed()
        service.on_api_request_succeeded(
            "conv-retry",
            turn_id="turn-1",
            api_call_count=1,
        )
        service.on_stream_end(
            "conv-retry",
            finished=False,
            error="late stale stream end from attempt 1",
            turn_id="turn-1",
            iteration=1,
        )
        await service.on_turn_completed(
            "conv-retry",
            chat_domain.TurnStatus.FINISHED,
            client_message_id="msg-1",
        )

        assert mid_snapshot == (
            chat_domain.ActiveTurnSnapshot(
                conversation_id="conv-retry",
                client_message_id="msg-1",
                accumulated_text="",
            ),
        )
        assert publisher.deltas == [
            chat_domain.DeltaEvent(
                conversation_id="conv-retry",
                delta="Partial ",
                reset=False,
            ),
            chat_domain.DeltaEvent(
                conversation_id="conv-retry",
                delta="Clean retry",
                reset=True,
            ),
        ]
        assert publisher.turns == [
            chat_domain.TurnEvent(
                conversation_id="conv-retry",
                status=chat_domain.TurnStatus.STARTED,
                client_message_id="msg-1",
            ),
            chat_domain.TurnEvent(
                conversation_id="conv-retry",
                status=chat_domain.TurnStatus.FINISHED,
                client_message_id="msg-1",
                error=None,
            ),
        ]

    async def test_should_report_second_iteration_failure_and_preserve_content_refusal(
        self,
    ) -> None:
        service, _, _, publisher, _ = _build_service()

        await service.on_turn_started("conv-multi", client_message_id="msg-1")
        service.on_api_request_succeeded(
            "conv-multi",
            turn_id="turn-1",
            api_call_count=1,
        )
        service.on_api_request_error(
            "conv-multi",
            chat_domain.TurnFailure(
                source=chat_domain.TurnFailureSource.API_REQUEST_ERROR,
                message="model declined to respond (content_filter)",
                turn_id="turn-1",
                api_call_count=2,
            ),
        )
        service.on_stream_end(
            "conv-multi",
            finished=True,
            error=None,
            turn_id="turn-1",
            iteration=2,
        )
        await service.on_turn_completed(
            "conv-multi",
            chat_domain.TurnStatus.FINISHED,
            client_message_id="msg-1",
        )

        assert publisher.turns[1] == chat_domain.TurnEvent(
            conversation_id="conv-multi",
            status=chat_domain.TurnStatus.FAILED,
            client_message_id="msg-1",
            error="model declined to respond (content_filter)",
        )

    async def test_should_keep_stopped_status_when_user_stops_failing_turn(
        self,
    ) -> None:
        service, _, _, publisher, _ = _build_service()

        await service.on_turn_started("conv-stop", client_message_id="msg-1")
        service.on_api_request_error(
            "conv-stop",
            chat_domain.TurnFailure(
                source=chat_domain.TurnFailureSource.API_REQUEST_ERROR,
                message="HTTP 500: transient",
                turn_id="turn-1",
                api_call_count=1,
            ),
        )
        await service.stop_turn(
            "conv-stop",
            sender=_DEFAULT_SENDER,
        )
        service.on_stream_end(
            "conv-stop",
            finished=False,
            error="cancelled",
            turn_id="turn-1",
            iteration=1,
        )
        await service.on_turn_completed(
            "conv-stop",
            chat_domain.TurnStatus.FINISHED,
            client_message_id="msg-1",
        )

        assert publisher.turns == [
            chat_domain.TurnEvent(
                conversation_id="conv-stop",
                status=chat_domain.TurnStatus.STARTED,
                client_message_id="msg-1",
            ),
            chat_domain.TurnEvent(
                conversation_id="conv-stop",
                status=chat_domain.TurnStatus.STOPPED,
                client_message_id="msg-1",
                error=None,
            ),
        ]

    async def test_should_ignore_stale_turn_errors_and_truncate_overlong_messages(
        self,
    ) -> None:
        service, _, _, publisher, _ = _build_service()
        long_error = "错误 🚨 " + ("x" * (activity.MAX_ERROR_MESSAGE_LENGTH + 40))

        await service.on_turn_started("conv-edge", client_message_id="msg-1")
        service.on_stream_end(
            "conv-edge",
            finished=False,
            error=long_error,
            turn_id="turn-1",
            iteration=1,
        )
        await service.on_turn_completed(
            "conv-edge",
            chat_domain.TurnStatus.FINISHED,
            client_message_id="msg-1",
        )

        await service.on_turn_started("conv-edge", client_message_id="msg-2")
        service.on_api_request_error(
            "conv-edge",
            chat_domain.TurnFailure(
                source=chat_domain.TurnFailureSource.API_REQUEST_ERROR,
                message="stale error from turn 1",
                turn_id="turn-1",
                api_call_count=1,
            ),
        )
        service.on_stream_end(
            "conv-edge",
            finished=False,
            error="stale stream error from turn 1",
            turn_id="turn-1",
            iteration=1,
        )
        await service.on_turn_completed(
            "conv-edge",
            chat_domain.TurnStatus.FINISHED,
            client_message_id="msg-2",
        )

        assert publisher.turns[1] == chat_domain.TurnEvent(
            conversation_id="conv-edge",
            status=chat_domain.TurnStatus.FAILED,
            client_message_id="msg-1",
            error="错误 🚨 " + ("x" * (activity.MAX_ERROR_MESSAGE_LENGTH - 6)) + "…",
        )

        assert publisher.turns[3] == chat_domain.TurnEvent(
            conversation_id="conv-edge",
            status=chat_domain.TurnStatus.FINISHED,
            client_message_id="msg-2",
            error=None,
        )

    async def test_should_emit_thought_and_tool_step_events_and_clear_interim_draft(
        self,
    ) -> None:
        clock_ms = [_FIXED_TIME_MS]

        def _clock() -> dt.datetime:
            return dt.datetime.fromtimestamp(clock_ms[0] / 1000, tz=dt.UTC)

        scheduler = _ManualFlushScheduler()
        log = messages.MemoryMessages()
        dedup = fakes.MemoryDedupStore()
        dispatcher = fakes.RecordingDispatcher()
        publisher = fakes.RecordingPublisher()
        service = chat_domain.ChatService(
            dataclasses.replace(
                stubs.CHAT,
                dedup_store=dedup,
                dispatcher=dispatcher,
                event_publisher=publisher,
                messages=log,
                clock=_clock,
                flush_scheduler=scheduler,
            ),
            delta_batch_config=chat_domain.DeltaBatchConfig(reply_hold_chars=0),
        )
        mid_turn_snapshot: list[chat_domain.ActiveTurnSnapshot] = []

        await service.send_message(
            chat_domain.InboundChatMessage(
                "conv-steps", "msg-1", "Find pasta", _DEFAULT_SENDER
            ),
        )
        await service.on_turn_started("conv-steps", client_message_id="msg-1")
        service.on_stream_delta("conv-steps", "Checking places...", turn_id="t-1")
        await scheduler.run_delayed()

        clock_ms[0] = _FIXED_TIME_MS + 200
        service.on_interim_message(
            "conv-steps",
            "Checking places...",
            turn_id="t-1",
        )
        interim_id = await service.on_assistant_reply(
            "conv-steps",
            "Checking places...",
            reply_to_client_message_id="msg-1",
            is_interim=True,
        )
        assert interim_id.startswith("interim-")

        clock_ms[0] = _FIXED_TIME_MS + 400
        service.on_tool_start(
            "conv-steps",
            activity.ToolStartInput(
                tool_name="web_search",
                tool_call_id="call-1",
                arguments='{"query": "pasta"}',
                turn_id="t-1",
            ),
        )
        await scheduler.run_immediate()
        mid_turn_snapshot.extend(service.snapshot_active_turns())

        clock_ms[0] = _FIXED_TIME_MS + 2_200
        service.on_tool_finish(
            "conv-steps",
            activity.ToolFinishInput(
                tool_name="web_search",
                tool_call_id="call-1",
                arguments='{"query": "pasta"}',
                result='{"results": ["Via Tessa"]}',
                duration_ms=1800,
                turn_id="t-1",
            ),
        )
        await service.on_assistant_reply(
            "conv-steps",
            "Try Via Tessa.",
            reply_to_client_message_id="msg-1",
            is_interim=False,
        )
        await service.on_turn_completed(
            "conv-steps",
            chat_domain.TurnStatus.FINISHED,
            client_message_id="msg-1",
        )

        assert mid_turn_snapshot == [
            chat_domain.ActiveTurnSnapshot(
                conversation_id="conv-steps",
                client_message_id="msg-1",
                accumulated_text="",
                steps=(
                    activity.ActivityStep(
                        step_id="thought-t-1-1",
                        kind=activity.StepKind.THOUGHT,
                        status=activity.StepStatus.COMPLETED,
                        text="Checking places...",
                    ),
                    activity.ActivityStep(
                        step_id="call-1",
                        kind=activity.StepKind.TOOL,
                        status=activity.StepStatus.RUNNING,
                        tool_name="web_search",
                        arguments='{"query": "pasta"}',
                    ),
                ),
            ),
        ]
        assert publisher.deltas == [
            chat_domain.DeltaEvent(
                conversation_id="conv-steps",
                delta="Checking places...",
                reset=False,
            ),
            chat_domain.DeltaEvent(
                conversation_id="conv-steps",
                delta="",
                reset=True,
            ),
        ]
        assert publisher.steps == [
            activity.StepEvent(
                conversation_id="conv-steps",
                step=activity.ActivityStep(
                    step_id="thought-t-1-1",
                    kind=activity.StepKind.THOUGHT,
                    status=activity.StepStatus.COMPLETED,
                    text="Checking places...",
                ),
            ),
            activity.StepEvent(
                conversation_id="conv-steps",
                step=activity.ActivityStep(
                    step_id="call-1",
                    kind=activity.StepKind.TOOL,
                    status=activity.StepStatus.RUNNING,
                    tool_name="web_search",
                    arguments='{"query": "pasta"}',
                ),
            ),
            activity.StepEvent(
                conversation_id="conv-steps",
                step=activity.ActivityStep(
                    step_id="call-1",
                    kind=activity.StepKind.TOOL,
                    status=activity.StepStatus.COMPLETED,
                    duration_ms=1800,
                    tool_name="web_search",
                    arguments='{"query": "pasta"}',
                    result='{"results": ["Via Tessa"]}',
                ),
            ),
        ]
        assert [msg.content for msg in publisher.messages] == [
            "Find pasta",
            "Try Via Tessa.",
        ]
        assert log.events[2].steps == (
            publisher.steps[0].step,
            publisher.steps[-1].step,
        )
        final_step_idx = publisher.timeline.index(publisher.steps[-1])
        final_msg_idx = publisher.timeline.index(publisher.messages[-1])
        assert final_step_idx < final_msg_idx

    async def test_should_finish_the_tools_a_script_ran_when_the_script_finishes(
        self,
    ) -> None:
        scheduler = _ManualFlushScheduler()
        service, _, _, publisher, _ = _build_service(scheduler=scheduler)

        await service.on_turn_started("news", client_message_id="ask")
        _run_script_with_tools(service, "news")
        await scheduler.run_immediate()
        publisher.steps.clear()
        service.on_tool_finish(
            "news",
            activity.ToolFinishInput(
                tool_name="execute_code",
                tool_call_id="script",
                duration_ms=10300,
                turn_id="turn",
            ),
        )
        await scheduler.run_immediate()

        assert [event.step for event in publisher.steps] == [
            activity.ActivityStep(
                "tool-turn-1",
                activity.StepKind.TOOL,
                activity.StepStatus.COMPLETED,
                tool_name="web_extract",
                arguments='{"urls":["https://a.example"]}',
            ),
            activity.ActivityStep(
                "tool-turn-2",
                activity.StepKind.TOOL,
                activity.StepStatus.COMPLETED,
                tool_name="terminal",
                arguments='{"command":"date"}',
            ),
            activity.ActivityStep(
                "tool-turn-3",
                activity.StepKind.TOOL,
                activity.StepStatus.COMPLETED,
                tool_name="web_extract",
                arguments='{"urls":["https://b.example"]}',
            ),
            activity.ActivityStep(
                "script",
                activity.StepKind.TOOL,
                activity.StepStatus.COMPLETED,
                duration_ms=10300,
                tool_name="execute_code",
            ),
        ]

    @pytest.mark.parametrize("reported", [2, None])
    async def test_should_tell_which_tool_a_broken_off_script_was_running(
        self, reported: int | None
    ) -> None:
        scheduler = _ManualFlushScheduler()
        service, _, _, publisher, _ = _build_service(scheduler=scheduler)

        await service.on_turn_started("news", client_message_id="ask")
        _run_script_with_tools(service, "news")
        await scheduler.run_immediate()
        publisher.steps.clear()
        service.on_tool_finish(
            "news",
            activity.ToolFinishInput(
                tool_name="execute_code",
                tool_call_id="script",
                duration_ms=300000,
                failed=True,
                error="Script timed out",
                turn_id="turn",
                script_tools_finished=reported,
            ),
        )
        await scheduler.run_immediate()

        assert [
            (event.step.step_id, event.step.status, event.step.error)
            for event in publisher.steps
        ] == [
            ("tool-turn-1", activity.StepStatus.COMPLETED, None),
            ("tool-turn-2", activity.StepStatus.COMPLETED, None),
            (
                "tool-turn-3",
                activity.StepStatus.FAILED,
                chat_domain.STOPPED_STEP_ERROR,
            ),
            ("script", activity.StepStatus.FAILED, "Script timed out"),
        ]

    async def test_should_finish_the_tools_that_ran_before_a_script_crashed(
        self,
    ) -> None:
        scheduler = _ManualFlushScheduler()
        service, _, _, publisher, _ = _build_service(scheduler=scheduler)

        await service.on_turn_started("news", client_message_id="ask")
        _run_script_with_tools(service, "news")
        await scheduler.run_immediate()
        publisher.steps.clear()
        service.on_tool_finish(
            "news",
            activity.ToolFinishInput(
                tool_name="execute_code",
                tool_call_id="script",
                duration_ms=900,
                failed=True,
                error="ValueError: page is empty",
                turn_id="turn",
                script_tools_finished=3,
            ),
        )
        await scheduler.run_immediate()

        assert [
            (event.step.step_id, event.step.status) for event in publisher.steps
        ] == [
            ("tool-turn-1", activity.StepStatus.COMPLETED),
            ("tool-turn-2", activity.StepStatus.COMPLETED),
            ("tool-turn-3", activity.StepStatus.COMPLETED),
            ("script", activity.StepStatus.FAILED),
        ]

    async def test_should_keep_the_tools_of_a_running_script_running(self) -> None:
        scheduler = _ManualFlushScheduler()
        service, _, _, publisher, _ = _build_service(scheduler=scheduler)

        await service.on_turn_started("news", client_message_id="ask")
        _run_script_with_tools(service, "news")
        await scheduler.run_immediate()

        assert [
            (event.step.step_id, event.step.status) for event in publisher.steps
        ] == [
            ("script", activity.StepStatus.RUNNING),
            ("tool-turn-1", activity.StepStatus.RUNNING),
            ("tool-turn-2", activity.StepStatus.RUNNING),
            ("tool-turn-3", activity.StepStatus.RUNNING),
        ]

    async def test_should_match_tool_calls_without_ids_and_report_failed_tool_steps(
        self,
    ) -> None:
        scheduler = _ManualFlushScheduler()
        service, _, _, publisher, _ = _build_service(scheduler=scheduler)

        await service.on_turn_started("conv-fail", client_message_id="msg-1")
        service.on_tool_start(
            "conv-fail",
            activity.ToolStartInput(
                tool_name="terminal",
                tool_call_id=None,
                arguments='{"command": "false"}',
                turn_id="t-2",
            ),
        )
        service.on_tool_finish(
            "conv-fail",
            activity.ToolFinishInput(
                tool_name="terminal",
                tool_call_id=None,
                arguments='{"command": "false"}',
                result='{"exit_code": 1}',
                duration_ms=0,
                failed=True,
                error="exit 1",
                turn_id="t-2",
            ),
        )
        await scheduler.run_immediate()

        assert publisher.steps == [
            activity.StepEvent(
                conversation_id="conv-fail",
                step=activity.ActivityStep(
                    step_id="tool-t-2-1",
                    kind=activity.StepKind.TOOL,
                    status=activity.StepStatus.RUNNING,
                    tool_name="terminal",
                    arguments='{"command": "false"}',
                ),
            ),
            activity.StepEvent(
                conversation_id="conv-fail",
                step=activity.ActivityStep(
                    step_id="tool-t-2-1",
                    kind=activity.StepKind.TOOL,
                    status=activity.StepStatus.FAILED,
                    duration_ms=0,
                    tool_name="terminal",
                    arguments='{"command": "false"}',
                    result='{"exit_code": 1}',
                    error="exit 1",
                ),
            ),
        ]


def _thinking(
    step_id: str,
    text: str,
    *,
    duration_ms: int | None = None,
) -> activity.ActivityStep:
    return activity.ActivityStep(
        step_id=step_id,
        kind=activity.StepKind.THOUGHT,
        status=(
            activity.StepStatus.RUNNING
            if duration_ms is None
            else activity.StepStatus.COMPLETED
        ),
        duration_ms=duration_ms,
        text=text,
    )


class TestChatServiceReplyHold:
    async def test_should_move_a_short_line_before_a_tool_to_activity_unshown(
        self,
    ) -> None:
        scheduler = _ManualFlushScheduler()
        service, _, _, publisher, _ = _build_service(
            scheduler=scheduler, delta_batch_config=chat_domain.DeltaBatchConfig()
        )

        await service.on_turn_started("trip", client_message_id="msg-1")
        service.on_stream_delta("trip", "I'll check your ", turn_id="t-1")
        service.on_stream_delta("trip", "重庆 plans first.", turn_id="t-1")
        await scheduler.run_delayed()
        assert service.snapshot_active_turns()[0].accumulated_text == ""
        service.on_stream_end("trip", finished=True, turn_id="t-1", iteration=1)
        service.on_interim_message(
            "trip", "I'll check your 重庆 plans first.", turn_id="t-1"
        )
        service.on_tool_start(
            "trip",
            activity.ToolStartInput(
                tool_name="calendar", tool_call_id="call-1", turn_id="t-1"
            ),
        )
        await scheduler.run_immediate()
        await scheduler.run_delayed()

        assert publisher.deltas == []
        assert [(event.step.kind, event.step.text) for event in publisher.steps] == [
            (activity.StepKind.THOUGHT, "I'll check your 重庆 plans first."),
            (activity.StepKind.TOOL, None),
        ]

    async def test_should_stream_the_whole_draft_once_it_outgrows_the_hold(
        self,
    ) -> None:
        scheduler = _ManualFlushScheduler()
        service, _, _, publisher, _ = _build_service(
            scheduler=scheduler,
            delta_batch_config=chat_domain.DeltaBatchConfig(reply_hold_chars=5),
        )

        await service.on_turn_started("trip", client_message_id="msg-1")
        service.on_stream_delta("trip", "Hello", turn_id="t-1")
        await scheduler.run_delayed()
        assert publisher.deltas == []
        service.on_stream_delta("trip", ",", turn_id="t-1")
        await scheduler.run_delayed()
        service.on_stream_delta("trip", " Ana", turn_id="t-1")
        await scheduler.run_delayed()

        assert [event.delta for event in publisher.deltas] == ["Hello,", " Ana"]

    async def test_should_deliver_a_reply_shorter_than_the_hold_as_its_final_message(
        self,
    ) -> None:
        scheduler = _ManualFlushScheduler()
        service, _, _, publisher, _ = _build_service(
            scheduler=scheduler, delta_batch_config=chat_domain.DeltaBatchConfig()
        )

        await service.on_turn_started("trip", client_message_id="msg-1")
        service.on_stream_delta("trip", "Yes.", turn_id="t-1")
        await scheduler.run_delayed()
        await service.on_assistant_reply(
            "trip", "Yes.", reply_to_client_message_id="msg-1"
        )

        assert publisher.deltas == []
        assert [event.content for event in publisher.messages] == ["Yes."]

    async def test_should_hold_the_next_draft_when_a_flush_was_queued_before_the_tool(
        self,
    ) -> None:
        scheduler = _ManualFlushScheduler()
        service, _, _, publisher, _ = _build_service(
            scheduler=scheduler,
            delta_batch_config=chat_domain.DeltaBatchConfig(
                max_bytes=30, reply_hold_chars=20
            ),
        )

        await service.on_turn_started("trip", client_message_id="msg-1")
        service.on_stream_delta("trip", "a" * 40, turn_id="t-1")
        service.on_tool_start(
            "trip",
            activity.ToolStartInput(
                tool_name="calendar", tool_call_id="call-1", turn_id="t-1"
            ),
        )
        service.on_stream_delta("trip", "Now the hotels.", turn_id="t-1")
        await scheduler.run_immediate()

        assert publisher.deltas == []

    async def test_should_clear_a_failed_attempt_when_its_retry_goes_straight_to_a_tool(
        self,
    ) -> None:
        scheduler = _ManualFlushScheduler()
        service, _, _, publisher, _ = _build_service(
            scheduler=scheduler,
            delta_batch_config=chat_domain.DeltaBatchConfig(reply_hold_chars=20),
        )

        await service.on_turn_started("trip", client_message_id="msg-1")
        service.on_stream_delta("trip", "a" * 40, turn_id="t-1")
        await scheduler.run_delayed()
        service.on_stream_end(
            "trip",
            finished=False,
            error="connection reset",
            turn_id="t-1",
            iteration=1,
        )
        service.on_stream_delta("trip", "Checking hotels.", turn_id="t-1")
        service.on_tool_start(
            "trip",
            activity.ToolStartInput(
                tool_name="calendar", tool_call_id="call-1", turn_id="t-1"
            ),
        )
        await scheduler.run_immediate()

        assert [(event.delta, event.reset) for event in publisher.deltas] == [
            ("a" * 40, False),
            ("", True),
        ]


class TestChatServiceReasoning:
    async def test_should_stream_reasoning_into_a_thought_until_a_tool_starts(
        self,
    ) -> None:
        scheduler = _ManualFlushScheduler()
        service, _, _, publisher, _ = _build_service(
            scheduler=scheduler,
            delta_batch_config=chat_domain.DeltaBatchConfig(
                interval=dt.timedelta(milliseconds=50),
            ),
        )
        snapshots: list[chat_domain.ActiveTurnSnapshot] = []

        await service.on_turn_started("trip", client_message_id="msg-1")
        service.on_reasoning_delta("trip", "Compare ", turn_id="t-1", iteration=1)
        await scheduler.run_delayed()
        await scheduler.run_immediate()

        scheduler.now += dt.timedelta(milliseconds=30)
        service.on_reasoning_delta("trip", "both routes", turn_id="t-1", iteration=1)
        service.on_reasoning_delta("trip", " 🚆", turn_id="t-1", iteration=1)
        assert scheduler.delayed[0].delay == 0.02
        scheduler.now += dt.timedelta(milliseconds=20)
        await scheduler.run_delayed()
        await scheduler.run_immediate()
        snapshots.extend(service.snapshot_active_turns())

        scheduler.now += dt.timedelta(seconds=1)
        service.on_tool_start(
            "trip",
            activity.ToolStartInput(
                tool_name="web_search",
                tool_call_id="call-1",
                arguments='{"query": "trains"}',
                turn_id="t-1",
            ),
        )
        await scheduler.run_immediate()

        streamed = _thinking(
            "reasoning-t-1-1",
            "Compare both routes 🚆",
        )
        assert snapshots == [
            chat_domain.ActiveTurnSnapshot(
                conversation_id="trip",
                client_message_id="msg-1",
                accumulated_text="",
                steps=(streamed,),
            )
        ]
        assert publisher.timeline == [
            chat_domain.TurnEvent(
                conversation_id="trip",
                status=chat_domain.TurnStatus.STARTED,
                client_message_id="msg-1",
            ),
            activity.StepEvent(
                "trip",
                _thinking("reasoning-t-1-1", "Compare "),
            ),
            activity.StepDeltaEvent("trip", streamed, "both routes 🚆"),
            activity.StepEvent(
                "trip",
                _thinking(
                    "reasoning-t-1-1",
                    "Compare both routes 🚆",
                    duration_ms=1050,
                ),
            ),
            activity.StepEvent(
                "trip",
                activity.ActivityStep(
                    step_id="call-1",
                    kind=activity.StepKind.TOOL,
                    status=activity.StepStatus.RUNNING,
                    tool_name="web_search",
                    arguments='{"query": "trains"}',
                ),
            ),
        ]

    async def test_should_start_a_thought_per_model_call_and_keep_late_text_on_its_own(
        self,
    ) -> None:
        scheduler = _ManualFlushScheduler()
        service, _, _, publisher, log = _build_service(scheduler=scheduler)

        await service.send_message(
            chat_domain.InboundChatMessage(
                "trip", "msg-1", "Which train?", _DEFAULT_SENDER
            ),
        )
        await service.on_turn_started("trip", client_message_id="msg-1")
        service.on_reasoning_delta("trip", "Plan A", turn_id="t-1", iteration=1)
        await scheduler.run_delayed()
        scheduler.now += dt.timedelta(milliseconds=200)
        service.on_api_request_succeeded("trip", turn_id="t-1", api_call_count=1)
        service.on_reasoning_delta("trip", " (late)", turn_id="t-1", iteration=1)
        service.on_reasoning_delta("trip", "Plan B", turn_id="t-1", iteration=2)
        service.on_reasoning_delta("trip", "stale", turn_id="t-1", iteration=1)
        await scheduler.run_delayed()
        scheduler.now += dt.timedelta(milliseconds=300)
        await service.on_assistant_reply(
            "trip",
            "Take the 9:10.",
            reply_to_client_message_id="msg-1",
        )

        first = _thinking(
            "reasoning-t-1-1",
            "Plan A (late)",
            duration_ms=200,
        )
        second = _thinking(
            "reasoning-t-1-2",
            "Plan B",
            duration_ms=300,
        )
        assert publisher.timeline[2:] == [
            activity.StepEvent(
                "trip",
                _thinking("reasoning-t-1-1", "Plan A"),
            ),
            activity.StepEvent(
                "trip",
                _thinking(
                    "reasoning-t-1-1",
                    "Plan A",
                    duration_ms=200,
                ),
            ),
            activity.StepDeltaEvent("trip", first, " (late)"),
            activity.StepEvent(
                "trip",
                _thinking("reasoning-t-1-2", "Plan B"),
            ),
            activity.StepEvent("trip", second),
            publisher.messages[-1],
        ]
        assert log.events[2].steps == (first, second)

    async def test_should_end_streamed_reasoning_at_the_step_text_limit(self) -> None:
        scheduler = _ManualFlushScheduler()
        service, _, _, publisher, _ = _build_service(scheduler=scheduler)
        opening = "a" * 60_000

        await service.on_turn_started("trip")
        service.on_reasoning_delta("trip", opening, turn_id="t-1", iteration=1)
        service.on_reasoning_delta("trip", "b" * 6_000, turn_id="t-1", iteration=1)
        service.on_reasoning_delta("trip", "ignored", turn_id="t-1", iteration=1)
        await scheduler.run_delayed()
        service.on_stream_delta("trip", "Done", turn_id="t-1")
        await scheduler.run_immediate()

        capped = f"{opening}{'b' * 5_533}…"
        assert publisher.timeline[1:4] == [
            activity.StepEvent(
                "trip",
                _thinking("reasoning-t-1-1", opening),
            ),
            activity.StepDeltaEvent(
                "trip",
                _thinking("reasoning-t-1-1", capped),
                f"{'b' * 5_533}…",
            ),
            activity.StepEvent(
                "trip",
                _thinking(
                    "reasoning-t-1-1",
                    capped,
                    duration_ms=0,
                ),
            ),
        ]

    async def test_should_resend_the_whole_thought_when_the_limit_cuts_sent_text(
        self,
    ) -> None:
        scheduler = _ManualFlushScheduler()
        service, _, _, publisher, _ = _build_service(scheduler=scheduler)
        opening = "a" * 65_535

        await service.on_turn_started("trip")
        service.on_reasoning_delta("trip", opening, turn_id="t-1", iteration=1)
        service.on_reasoning_delta("trip", "é", turn_id="t-1", iteration=1)
        await scheduler.run_delayed()
        await scheduler.run_immediate()

        assert publisher.step_deltas == []
        assert publisher.steps == [
            activity.StepEvent(
                "trip",
                _thinking("reasoning-t-1-1", opening),
            ),
            activity.StepEvent(
                "trip",
                _thinking(
                    "reasoning-t-1-1",
                    f"{'a' * 65_533}…",
                ),
            ),
        ]
