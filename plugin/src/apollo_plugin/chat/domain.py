from __future__ import annotations

import dataclasses
import datetime as dt
import enum
import re
from typing import TYPE_CHECKING, Protocol

if TYPE_CHECKING:
    from collections.abc import Callable

INBOX_CHAT_ID = "inbox"
MAX_IDENTIFIER_LENGTH = 128
MAX_MESSAGE_TEXT_BYTES = 512 * 1024
DEFAULT_DEDUP_RETENTION = dt.timedelta(days=7)
DEFAULT_TRANSCRIPT_LOOKUP_LIMIT = 20

_IDENTIFIER_PATTERN = re.compile(
    rf"^[A-Za-z0-9][A-Za-z0-9._-]{{0,{MAX_IDENTIFIER_LENGTH - 1}}}$",
)


class TurnStatus(enum.StrEnum):
    STARTED = "started"
    FINISHED = "finished"
    STOPPED = "stopped"
    FAILED = "failed"


class MessageRole(enum.StrEnum):
    USER = "user"
    ASSISTANT = "assistant"


class ChatError(Exception):
    def __init__(self, details: str) -> None:
        super().__init__(details)
        self.details = details


class InvalidChatParamsError(ChatError):
    pass


class GatewayUnavailableError(ChatError):
    def __init__(
        self,
        details: str = "Hermes gateway is not ready to accept messages",
    ) -> None:
        super().__init__(details)


@dataclasses.dataclass(frozen=True)
class AuthenticatedSender:
    device_id: str
    device_name: str


@dataclasses.dataclass(frozen=True)
class SendMessageRequest:
    conversation_id: str
    client_message_id: str
    text: str


@dataclasses.dataclass(frozen=True)
class SendMessageResult:
    conversation_id: str
    client_message_id: str
    deduplicated: bool


@dataclasses.dataclass(frozen=True)
class InboundChatMessage:
    conversation_id: str
    client_message_id: str
    text: str
    sender: AuthenticatedSender


@dataclasses.dataclass(frozen=True)
class TurnEvent:
    conversation_id: str
    status: TurnStatus
    timestamp_ms: int
    client_message_id: str | None = None
    error: str | None = None


@dataclasses.dataclass(frozen=True)
class ChatMessageEvent:
    conversation_id: str
    role: MessageRole
    content: str
    timestamp_ms: int
    message_id: int | None = None
    client_message_id: str | None = None


@dataclasses.dataclass(frozen=True)
class PersistedMessage:
    message_id: int
    role: MessageRole
    content: str
    timestamp_ms: int
    platform_message_id: str | None = None


class ClientMessageDedupStore(Protocol):
    def try_record(
        self,
        client_message_id: str,
        conversation_id: str,
        created_at: dt.datetime,
    ) -> bool: ...

    def delete(self, client_message_id: str) -> None: ...

    def prune_older_than(self, cutoff: dt.datetime) -> int: ...


class ChatTurnDispatcher(Protocol):
    async def dispatch_message(self, message: InboundChatMessage) -> None: ...


class ConversationTranscriptReader(Protocol):
    async def find_recent_messages(
        self,
        conversation_id: str,
        *,
        limit: int = DEFAULT_TRANSCRIPT_LOOKUP_LIMIT,
    ) -> tuple[PersistedMessage, ...]: ...


class ChatEventPublisher(Protocol):
    async def publish_turn(self, event: TurnEvent) -> None: ...

    async def publish_message(self, event: ChatMessageEvent) -> None: ...


def _validate_identifier(raw: str, field_name: str) -> str:
    if not raw or len(raw) > MAX_IDENTIFIER_LENGTH:
        msg = f"{field_name} must be between 1 and {MAX_IDENTIFIER_LENGTH} characters"
        raise InvalidChatParamsError(msg)
    if ".." in raw or _IDENTIFIER_PATTERN.fullmatch(raw) is None:
        msg = f"{field_name} contains invalid characters"
        raise InvalidChatParamsError(msg)
    return raw


def validate_conversation_id(raw: str) -> str:
    validated = _validate_identifier(raw, "conversation_id")
    if validated.lower() == INBOX_CHAT_ID:
        msg = f"conversation_id {INBOX_CHAT_ID!r} is reserved"
        raise InvalidChatParamsError(msg)
    return validated


def validate_client_message_id(raw: str) -> str:
    return _validate_identifier(raw, "client_message_id")


def validate_message_text(raw: str) -> str:
    if not raw.strip():
        msg = "text must not be empty"
        raise InvalidChatParamsError(msg)
    if len(raw.encode("utf-8")) > MAX_MESSAGE_TEXT_BYTES:
        msg = f"text exceeds maximum size of {MAX_MESSAGE_TEXT_BYTES} bytes"
        raise InvalidChatParamsError(msg)
    return raw


def datetime_to_epoch_ms(value: dt.datetime) -> int:
    return round(value.timestamp() * 1000)


class ChatService:
    def __init__(
        self,
        *,
        dedup_store: ClientMessageDedupStore,
        dispatcher: ChatTurnDispatcher,
        event_publisher: ChatEventPublisher,
        transcript_reader: ConversationTranscriptReader,
        clock: Callable[[], dt.datetime],
    ) -> None:
        self._dedup_store = dedup_store
        self._dispatcher = dispatcher
        self._event_publisher = event_publisher
        self._transcript_reader = transcript_reader
        self._clock = clock
        self._watermarks: dict[str, int] = {}

    async def send_message(
        self,
        request: SendMessageRequest,
        *,
        sender: AuthenticatedSender,
    ) -> SendMessageResult:
        conversation_id = validate_conversation_id(request.conversation_id)
        client_message_id = validate_client_message_id(request.client_message_id)
        text = validate_message_text(request.text)

        now = self._clock()
        self._dedup_store.prune_older_than(now - DEFAULT_DEDUP_RETENTION)

        inserted = self._dedup_store.try_record(
            client_message_id=client_message_id,
            conversation_id=conversation_id,
            created_at=now,
        )
        if not inserted:
            return SendMessageResult(
                conversation_id=conversation_id,
                client_message_id=client_message_id,
                deduplicated=True,
            )

        inbound = InboundChatMessage(
            conversation_id=conversation_id,
            client_message_id=client_message_id,
            text=text,
            sender=sender,
        )
        try:
            await self._dispatcher.dispatch_message(inbound)
        except Exception:
            self._dedup_store.delete(client_message_id)
            raise

        await self._event_publisher.publish_message(
            ChatMessageEvent(
                conversation_id=conversation_id,
                role=MessageRole.USER,
                content=text,
                timestamp_ms=datetime_to_epoch_ms(now),
                message_id=None,
                client_message_id=client_message_id,
            ),
        )
        return SendMessageResult(
            conversation_id=conversation_id,
            client_message_id=client_message_id,
            deduplicated=False,
        )

    async def on_turn_started(
        self,
        conversation_id: str,
        *,
        client_message_id: str | None = None,
    ) -> None:
        if conversation_id not in self._watermarks:
            recent = await self._transcript_reader.find_recent_messages(conversation_id)
            self._watermarks[conversation_id] = max(
                (msg.message_id for msg in recent),
                default=0,
            )

        await self._event_publisher.publish_turn(
            TurnEvent(
                conversation_id=conversation_id,
                status=TurnStatus.STARTED,
                timestamp_ms=self._now_ms(),
                client_message_id=client_message_id,
            ),
        )

    async def on_assistant_reply(
        self,
        conversation_id: str,
        content: str,
        *,
        reply_to_client_message_id: str | None = None,
    ) -> str:
        recent = await self._transcript_reader.find_recent_messages(conversation_id)
        baseline_id = self._watermarks.get(conversation_id, 0)
        new_rows = tuple(row for row in recent if row.message_id > baseline_id)

        user_row = _match_user_row(new_rows, reply_to_client_message_id)
        if user_row is not None:
            await self._publish_persisted_user_row(
                conversation_id,
                user_row,
                reply_to_client_message_id=reply_to_client_message_id,
            )

        min_message_id = user_row.message_id if user_row is not None else baseline_id
        require_user_anchor = (
            reply_to_client_message_id is not None and user_row is None
        )
        assistant_row = _match_assistant_row(
            new_rows,
            content=content,
            min_message_id=min_message_id,
            require_user_anchor=require_user_anchor,
        )
        return await self._publish_assistant_reply(
            conversation_id,
            content,
            assistant_row=assistant_row,
        )

    async def _publish_persisted_user_row(
        self,
        conversation_id: str,
        user_row: PersistedMessage,
        *,
        reply_to_client_message_id: str | None,
    ) -> None:
        await self._event_publisher.publish_message(
            ChatMessageEvent(
                conversation_id=conversation_id,
                role=MessageRole.USER,
                content=user_row.content,
                timestamp_ms=user_row.timestamp_ms,
                message_id=user_row.message_id,
                client_message_id=(
                    user_row.platform_message_id or reply_to_client_message_id
                ),
            ),
        )
        self._advance_watermark(conversation_id, user_row.message_id)

    async def _publish_assistant_reply(
        self,
        conversation_id: str,
        content: str,
        *,
        assistant_row: PersistedMessage | None,
    ) -> str:
        if assistant_row is not None:
            self._advance_watermark(conversation_id, assistant_row.message_id)
            await self._event_publisher.publish_message(
                ChatMessageEvent(
                    conversation_id=conversation_id,
                    role=MessageRole.ASSISTANT,
                    content=content,
                    timestamp_ms=assistant_row.timestamp_ms,
                    message_id=assistant_row.message_id,
                ),
            )
            return str(assistant_row.message_id)

        now_ms = self._now_ms()
        await self._event_publisher.publish_message(
            ChatMessageEvent(
                conversation_id=conversation_id,
                role=MessageRole.ASSISTANT,
                content=content,
                timestamp_ms=now_ms,
                message_id=None,
            ),
        )
        return f"ephemeral-{now_ms}"

    async def on_turn_completed(
        self,
        conversation_id: str,
        status: TurnStatus,
        *,
        client_message_id: str | None = None,
        error: str | None = None,
    ) -> None:
        await self._event_publisher.publish_turn(
            TurnEvent(
                conversation_id=conversation_id,
                status=status,
                timestamp_ms=self._now_ms(),
                client_message_id=client_message_id,
                error=error,
            ),
        )

    def _advance_watermark(self, conversation_id: str, message_id: int) -> None:
        current = self._watermarks.get(conversation_id, 0)
        if message_id > current:
            self._watermarks[conversation_id] = message_id

    def _now_ms(self) -> int:
        return datetime_to_epoch_ms(self._clock())


def _match_user_row(
    rows: tuple[PersistedMessage, ...],
    reply_to_client_message_id: str | None,
) -> PersistedMessage | None:
    if reply_to_client_message_id is not None:
        for row in reversed(rows):
            if (
                row.role is MessageRole.USER
                and row.platform_message_id == reply_to_client_message_id
            ):
                return row
    for row in reversed(rows):
        if row.role is MessageRole.USER:
            return row
    return None


def _match_assistant_row(
    rows: tuple[PersistedMessage, ...],
    *,
    content: str,
    min_message_id: int,
    require_user_anchor: bool,
) -> PersistedMessage | None:
    if require_user_anchor:
        return None

    candidates = [
        row
        for row in rows
        if row.role is MessageRole.ASSISTANT and row.message_id > min_message_id
    ]
    for row in reversed(candidates):
        if row.content == content:
            return row
    for row in reversed(candidates):
        if row.content.strip():
            return row
    return None
