from __future__ import annotations

import collections
import dataclasses
import datetime as dt
import enum
import re
from typing import TYPE_CHECKING, Protocol

if TYPE_CHECKING:
    from collections.abc import Callable, Coroutine

INBOX_CHAT_ID = "inbox"
MAX_IDENTIFIER_LENGTH = 128
MAX_MESSAGE_TEXT_BYTES = 512 * 1024
DEFAULT_DEDUP_RETENTION = dt.timedelta(days=7)
DEFAULT_TRANSCRIPT_LOOKUP_LIMIT = 20
DEFAULT_DELTA_BATCH_INTERVAL = dt.timedelta(milliseconds=50)
DEFAULT_DELTA_BATCH_MAX_BYTES = 4096
_COMPLETED_TURN_ID_HISTORY_SIZE = 128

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
class StopTurnRequest:
    conversation_id: str


@dataclasses.dataclass(frozen=True)
class StopTurnResult:
    conversation_id: str
    stopped: bool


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
class DeltaEvent:
    conversation_id: str
    delta: str
    timestamp_ms: int
    reset: bool = False


@dataclasses.dataclass(frozen=True)
class ActiveTurnSnapshot:
    conversation_id: str
    started_timestamp_ms: int
    client_message_id: str | None
    accumulated_text: str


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

    async def stop_conversation(
        self,
        conversation_id: str,
        *,
        sender: AuthenticatedSender,
    ) -> bool: ...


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

    async def publish_delta(self, event: DeltaEvent) -> None: ...


class TimerHandle(Protocol):
    def cancel(self) -> None: ...


class DeltaFlushScheduler(Protocol):
    def schedule_later(
        self,
        delay_seconds: float,
        callback: Callable[[], Coroutine[object, object, None]],
    ) -> TimerHandle: ...

    def schedule_soon(
        self,
        callback: Callable[[], Coroutine[object, object, None]],
    ) -> None: ...


class TurnLifecycleListener(Protocol):
    def on_turn_started(self, conversation_id: str) -> None: ...

    def on_turn_completed(self, conversation_id: str) -> None: ...


@dataclasses.dataclass(frozen=True)
class DeltaBatchConfig:
    interval: dt.timedelta = DEFAULT_DELTA_BATCH_INTERVAL
    max_bytes: int = DEFAULT_DELTA_BATCH_MAX_BYTES


@dataclasses.dataclass(frozen=True)
class ChatDependencies:
    dedup_store: ClientMessageDedupStore
    dispatcher: ChatTurnDispatcher
    event_publisher: ChatEventPublisher
    transcript_reader: ConversationTranscriptReader
    clock: Callable[[], dt.datetime]
    flush_scheduler: DeltaFlushScheduler
    turn_lifecycle_listener: TurnLifecycleListener | None = None


@dataclasses.dataclass
class _ActiveTurnState:
    conversation_id: str
    started_timestamp_ms: int
    client_message_id: str | None
    hermes_turn_id: str | None = None
    emitted_chunks: list[str] = dataclasses.field(default_factory=list)
    pending_chunks: list[str] = dataclasses.field(default_factory=list)
    pending_bytes: int = 0
    flush_timer: TimerHandle | None = None
    flush_in_progress: bool = False
    stream_sealed: bool = False
    stop_requested: bool = False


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
        deps: ChatDependencies,
        *,
        delta_batch_config: DeltaBatchConfig | None = None,
    ) -> None:
        self._dedup_store = deps.dedup_store
        self._dispatcher = deps.dispatcher
        self._event_publisher = deps.event_publisher
        self._transcript_reader = deps.transcript_reader
        self._clock = deps.clock
        self._flush_scheduler = deps.flush_scheduler
        self._turn_lifecycle_listener = deps.turn_lifecycle_listener
        self._delta_batch_config = (
            delta_batch_config if delta_batch_config is not None else DeltaBatchConfig()
        )
        self._watermarks: dict[str, int] = {}
        self._active_turns: dict[str, _ActiveTurnState] = {}
        self._completed_turn_ids: collections.deque[str] = collections.deque(
            maxlen=_COMPLETED_TURN_ID_HISTORY_SIZE,
        )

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

    async def stop_turn(
        self,
        request: StopTurnRequest,
        *,
        sender: AuthenticatedSender,
    ) -> StopTurnResult:
        conversation_id = validate_conversation_id(request.conversation_id)
        turn = self._active_turns.get(conversation_id)
        if turn is None:
            stopped = await self._dispatcher.stop_conversation(
                conversation_id,
                sender=sender,
            )
            return StopTurnResult(conversation_id=conversation_id, stopped=stopped)

        prior_stop_requested = turn.stop_requested
        prior_sealed = turn.stream_sealed
        turn.stop_requested = True
        self._seal_turn_stream(turn)

        try:
            await self._dispatcher.stop_conversation(
                conversation_id,
                sender=sender,
            )
        except Exception:
            turn.stop_requested = prior_stop_requested
            turn.stream_sealed = prior_sealed
            raise
        return StopTurnResult(conversation_id=conversation_id, stopped=True)

    def has_active_turn(self, conversation_id: str) -> bool:
        return conversation_id in self._active_turns

    def snapshot_active_turns(self) -> tuple[ActiveTurnSnapshot, ...]:
        return tuple(
            ActiveTurnSnapshot(
                conversation_id=turn.conversation_id,
                started_timestamp_ms=turn.started_timestamp_ms,
                client_message_id=turn.client_message_id,
                accumulated_text="".join(turn.emitted_chunks),
            )
            for turn in self._active_turns.values()
            if not turn.stream_sealed
        )

    def clear_conversation_state(self, conversation_id: str) -> None:
        self._watermarks.pop(conversation_id, None)

    def close(self) -> None:
        for turn in self._active_turns.values():
            self._cancel_flush_timer(turn)
        self._active_turns.clear()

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

        previous = self._active_turns.get(conversation_id)
        if previous is not None:
            self._seal_turn_stream(previous)

        now_ms = self._now_ms()
        self._active_turns[conversation_id] = _ActiveTurnState(
            conversation_id=conversation_id,
            started_timestamp_ms=now_ms,
            client_message_id=client_message_id,
        )
        await self._event_publisher.publish_turn(
            TurnEvent(
                conversation_id=conversation_id,
                status=TurnStatus.STARTED,
                timestamp_ms=now_ms,
                client_message_id=client_message_id,
            ),
        )
        if self._turn_lifecycle_listener is not None:
            self._turn_lifecycle_listener.on_turn_started(conversation_id)

    def on_stream_delta(
        self,
        conversation_id: str,
        delta: str,
        *,
        turn_id: str | None = None,
    ) -> None:
        if not delta:
            return
        if turn_id is not None and turn_id in self._completed_turn_ids:
            return
        turn = self._active_turns.get(conversation_id)
        if turn is None or turn.stream_sealed:
            return
        if turn_id is not None and turn.hermes_turn_id is None:
            turn.hermes_turn_id = turn_id

        turn.pending_chunks.append(delta)
        turn.pending_bytes += len(delta.encode("utf-8"))

        if turn.pending_bytes >= self._delta_batch_config.max_bytes:
            self._cancel_flush_timer(turn)
            if not turn.flush_in_progress:
                self._flush_scheduler.schedule_soon(
                    lambda: self._drain_pending_deltas(conversation_id, turn),
                )
            return

        if turn.flush_timer is None and not turn.flush_in_progress:
            self._arm_flush_timer(conversation_id, turn)

    async def on_assistant_reply(
        self,
        conversation_id: str,
        content: str,
        *,
        reply_to_client_message_id: str | None = None,
        is_interim: bool = False,
    ) -> str:
        recent = await self._transcript_reader.find_recent_messages(conversation_id)
        baseline_id = self._watermarks.get(conversation_id, 0)
        new_rows = tuple(row for row in recent if row.message_id > baseline_id)

        user_row = _match_user_row(new_rows, reply_to_client_message_id)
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
        active_turn = self._active_turns.get(conversation_id)
        if active_turn is not None and _is_final_turn_reply(
            active_turn,
            assistant_row=assistant_row,
            reply_to_client_message_id=reply_to_client_message_id,
            is_interim=is_interim,
        ):
            self._seal_turn_stream(active_turn)

        if user_row is not None:
            await self._publish_persisted_user_row(
                conversation_id,
                user_row,
                reply_to_client_message_id=reply_to_client_message_id,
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
        turn = self._active_turns.pop(conversation_id, None)
        effective_status = status
        if turn is not None:
            self._seal_turn_stream(turn)
            if turn.stop_requested and status is TurnStatus.FINISHED:
                effective_status = TurnStatus.STOPPED

        await self._event_publisher.publish_turn(
            TurnEvent(
                conversation_id=conversation_id,
                status=effective_status,
                timestamp_ms=self._now_ms(),
                client_message_id=client_message_id,
                error=error,
            ),
        )
        if self._turn_lifecycle_listener is not None:
            self._turn_lifecycle_listener.on_turn_completed(conversation_id)

    def _has_drainable_deltas(
        self,
        conversation_id: str,
        turn: _ActiveTurnState,
    ) -> bool:
        return (
            self._active_turns.get(conversation_id) is turn
            and not turn.stream_sealed
            and bool(turn.pending_chunks)
        )

    async def _drain_pending_deltas(
        self,
        conversation_id: str,
        turn: _ActiveTurnState,
    ) -> None:
        if self._active_turns.get(conversation_id) is not turn:
            return
        if turn.flush_in_progress:
            return
        turn.flush_timer = None
        turn.flush_in_progress = True
        try:
            while self._has_drainable_deltas(conversation_id, turn):
                batch = "".join(turn.pending_chunks)
                turn.pending_chunks.clear()
                turn.pending_bytes = 0
                turn.emitted_chunks.append(batch)
                await self._event_publisher.publish_delta(
                    DeltaEvent(
                        conversation_id=conversation_id,
                        delta=batch,
                        timestamp_ms=self._now_ms(),
                        reset=False,
                    ),
                )
                if not self._has_drainable_deltas(conversation_id, turn):
                    return
                if turn.pending_bytes < self._delta_batch_config.max_bytes:
                    self._arm_flush_timer(conversation_id, turn)
                    return
        finally:
            turn.flush_in_progress = False

    def _arm_flush_timer(
        self,
        conversation_id: str,
        turn: _ActiveTurnState,
    ) -> None:
        delay_seconds = self._delta_batch_config.interval.total_seconds()
        turn.flush_timer = self._flush_scheduler.schedule_later(
            delay_seconds,
            lambda: self._drain_pending_deltas(conversation_id, turn),
        )

    def _seal_turn_stream(self, turn: _ActiveTurnState) -> None:
        turn.stream_sealed = True
        self._cancel_flush_timer(turn)
        turn.pending_chunks.clear()
        turn.pending_bytes = 0
        if (
            turn.hermes_turn_id is not None
            and turn.hermes_turn_id not in self._completed_turn_ids
        ):
            self._completed_turn_ids.append(turn.hermes_turn_id)

    def _cancel_flush_timer(self, turn: _ActiveTurnState) -> None:
        if turn.flush_timer is not None:
            turn.flush_timer.cancel()
            turn.flush_timer = None

    def _advance_watermark(self, conversation_id: str, message_id: int) -> None:
        current = self._watermarks.get(conversation_id, 0)
        if message_id > current:
            self._watermarks[conversation_id] = message_id

    def _now_ms(self) -> int:
        return datetime_to_epoch_ms(self._clock())


def _is_final_turn_reply(
    active_turn: _ActiveTurnState,
    *,
    assistant_row: PersistedMessage | None,
    reply_to_client_message_id: str | None,
    is_interim: bool,
) -> bool:
    if is_interim:
        return False
    if assistant_row is not None:
        return True
    return (
        reply_to_client_message_id is not None
        and active_turn.client_message_id == reply_to_client_message_id
    )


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
