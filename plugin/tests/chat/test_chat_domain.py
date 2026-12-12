from __future__ import annotations

import asyncio
import datetime as dt

import pytest

from apollo_plugin.chat import domain as chat_domain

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
    def __init__(self, *, error: Exception | None = None) -> None:
        self.dispatched: list[chat_domain.InboundChatMessage] = []
        self.error = error

    async def dispatch_message(
        self,
        message: chat_domain.InboundChatMessage,
    ) -> None:
        if self.error is not None:
            raise self.error
        self.dispatched.append(message)


class _RecordingPublisher:
    def __init__(self) -> None:
        self.turns: list[chat_domain.TurnEvent] = []
        self.messages: list[chat_domain.ChatMessageEvent] = []

    async def publish_turn(self, event: chat_domain.TurnEvent) -> None:
        self.turns.append(event)

    async def publish_message(self, event: chat_domain.ChatMessageEvent) -> None:
        self.messages.append(event)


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
    publisher: _RecordingPublisher | None = None,
    transcript_reader: _FakeTranscriptReader | None = None,
    now: dt.datetime = _FIXED_TIME,
) -> tuple[
    chat_domain.ChatService,
    _InMemoryDedupStore,
    _RecordingDispatcher,
    _RecordingPublisher,
    _FakeTranscriptReader,
]:
    store = dedup_store if dedup_store is not None else _InMemoryDedupStore()
    disp = dispatcher if dispatcher is not None else _RecordingDispatcher()
    pub = publisher if publisher is not None else _RecordingPublisher()
    reader = (
        transcript_reader if transcript_reader is not None else _FakeTranscriptReader()
    )
    service = chat_domain.ChatService(
        dedup_store=store,
        dispatcher=disp,
        event_publisher=pub,
        transcript_reader=reader,
        clock=lambda: now,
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
