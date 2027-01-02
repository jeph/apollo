from __future__ import annotations

import asyncio
import collections
import dataclasses
import datetime as dt
import enum
import itertools
import re
from typing import TYPE_CHECKING, Protocol, TypeAlias

from apollo_plugin.chat import activity, talk
from apollo_plugin.chat import attachments as media
from apollo_plugin.inbox import domain as inbox_domain

if TYPE_CHECKING:
    from collections.abc import Callable, Coroutine

    from apollo_plugin.live import call_context as live_context
    from apollo_plugin.shared import device_platform

MAX_IDENTIFIER_LENGTH = 128
MAX_MESSAGE_TEXT_BYTES = 512 * 1024
DEFAULT_DEDUP_RETENTION = dt.timedelta(days=7)
DEFAULT_DELTA_BATCH_INTERVAL = dt.timedelta(milliseconds=64)

DEFAULT_DELTA_BATCH_MAX_BYTES = 4096
DEFAULT_REPLY_HOLD_CHARS = 200
DEFAULT_STREAM_ERROR_MESSAGE = "Response stream interrupted"
STOPPED_STEP_ERROR = "Stopped before it finished"
_COMPLETED_TURN_ID_HISTORY_SIZE = 128
STEER_COMMAND = "/steer"
_FOLLOW_UP_PREFIX = re.compile(rf"^\s*(?:/queue|{STEER_COMMAND})(?:\s+|$)")

_IDENTIFIER_PATTERN = re.compile(
    rf"^[A-Za-z0-9][A-Za-z0-9._-]{{0,{MAX_IDENTIFIER_LENGTH - 1}}}$",
)


class TurnStatus(enum.StrEnum):
    STARTED = "started"
    FINISHED = "finished"
    STOPPED = "stopped"
    FAILED = "failed"


class PendingKind(enum.StrEnum):
    QUEUED = "queued"
    STEERING = "steering"
    DEFERRED_STEER = "deferred_steer"
    REMOVED = "removed"


class MessageRole(enum.StrEnum):
    USER = "user"
    ASSISTANT = "assistant"


class TurnFailureSource(enum.StrEnum):
    API_REQUEST_ERROR = "api_request_error"
    STREAM_END_ERROR = "stream_end_error"


@dataclasses.dataclass(frozen=True)
class TurnFailure:
    source: TurnFailureSource
    message: str
    turn_id: str | None = None
    api_call_count: int | None = None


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
class SendMessageResult:
    deduplicated: bool
    attachments: tuple[media.Attachment, ...] = ()
    pending: bool = False


@dataclasses.dataclass(frozen=True)
class InboundChatMessage:
    conversation_id: str
    client_message_id: str
    text: str
    sender: AuthenticatedSender
    reply_to: inbox_domain.InboxCard | None = None
    attachments: tuple[media.Upload, ...] = ()
    screen_platform: device_platform.DevicePlatform | None = None
    can_control_android: bool = False
    from_live: bool = False
    was_typed: bool = False
    call_context: tuple[live_context.SpokenTurn, ...] = ()
    spoken_lines: tuple[talk.SpokenLine, ...] = ()

    @property
    def follow_up_text(self) -> str | None:
        match = _FOLLOW_UP_PREFIX.match(self.text)
        return self.text[match.end() :] if match else None


@dataclasses.dataclass(frozen=True)
class TurnEvent:
    conversation_id: str
    status: TurnStatus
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
    is_failure: bool = False
    is_unfinished: bool = False
    attachments: tuple[media.Attachment, ...] = ()
    is_update: bool = False
    pending_kind: PendingKind | None = None
    steps: tuple[activity.ActivityStep, ...] | None = None
    merged_client_message_ids: tuple[str, ...] = ()
    steering_lines: tuple[int, ...] = ()
    spoken_lines: tuple[talk.SpokenLine, ...] = ()


@dataclasses.dataclass(frozen=True)
class DeltaEvent:
    conversation_id: str
    delta: str
    reset: bool = False


@dataclasses.dataclass(frozen=True)
class ActiveTurnSnapshot:
    conversation_id: str
    client_message_id: str | None
    accumulated_text: str
    steps: tuple[activity.ActivityStep, ...] = ()
    guidance: tuple[ChatMessageEvent, ...] = ()


class MessageStore(Protocol):
    def save(self, event: ChatMessageEvent) -> ChatMessageEvent: ...

    def contains_client(self, client_message_id: str) -> bool: ...

    def append_spoken_lines(
        self, conversation_id: str, lines: tuple[talk.SpokenLine, ...]
    ) -> talk.SpokenLinesEvent | None: ...

    def keep_untold_talk(
        self, conversation_id: str, lines: tuple[talk.SpokenLine, ...]
    ) -> None: ...

    def take_untold_talk(self, conversation_id: str) -> tuple[talk.SpokenLine, ...]: ...


class ClientMessageDedupStore(Protocol):
    def try_record(self, client_message_id: str, created_at: dt.datetime) -> bool: ...

    def delete(self, client_message_id: str) -> None: ...

    def prune_older_than(self, cutoff: dt.datetime) -> int: ...


class ChatTurnDispatcher(Protocol):
    async def dispatch_message(
        self, message: InboundChatMessage
    ) -> PendingKind | None: ...

    async def cancel_queued(
        self,
        conversation_id: str,
        client_message_id: str,
        *,
        sender: AuthenticatedSender,
    ) -> bool: ...

    async def stop_conversation(
        self,
        conversation_id: str,
        *,
        sender: AuthenticatedSender,
    ) -> bool: ...


class ChatEventPublisher(Protocol):
    async def publish_turn(self, event: TurnEvent) -> None: ...

    async def publish_message(self, event: ChatMessageEvent) -> None: ...

    async def publish_spoken_lines(self, event: talk.SpokenLinesEvent) -> None: ...

    async def publish_delta(self, event: DeltaEvent) -> None: ...

    async def publish_step(self, event: activity.StepEvent) -> None: ...

    async def publish_step_delta(self, event: activity.StepDeltaEvent) -> None: ...


class TimerHandle(Protocol):
    def cancel(self) -> object: ...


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

    def on_call_saved(self, conversation_id: str) -> None: ...


@dataclasses.dataclass(frozen=True)
class DeltaBatchConfig:
    interval: dt.timedelta = DEFAULT_DELTA_BATCH_INTERVAL
    max_bytes: int = DEFAULT_DELTA_BATCH_MAX_BYTES
    reply_hold_chars: int = DEFAULT_REPLY_HOLD_CHARS


_DEFAULT_DELTA_BATCH = DeltaBatchConfig()


@dataclasses.dataclass(frozen=True)
class ChatDependencies:
    dedup_store: ClientMessageDedupStore
    dispatcher: ChatTurnDispatcher
    event_publisher: ChatEventPublisher
    messages: MessageStore
    clock: Callable[[], dt.datetime]
    flush_scheduler: DeltaFlushScheduler
    turn_lifecycle_listener: TurnLifecycleListener
    has_active_prompt: Callable[[str], bool]
    inbox: inbox_domain.InboxService
    attachment_store: media.Store
    create_delta_filter: Callable[[], Callable[[str], str]]


@dataclasses.dataclass
class _ReasoningStream:
    step_id: str
    iteration: int | None
    started_ms: int
    pending_chunks: list[str] = dataclasses.field(default_factory=list)
    pending_bytes: int = 0
    last_flush_at: dt.datetime | None = None
    flush_timer: TimerHandle | None = None
    duration_ms: int | None = None
    truncated: bool = False

    @property
    def is_open(self) -> bool:
        return self.duration_ms is None


_StepStreamItem: TypeAlias = (
    activity.StepEvent | activity.StepDeltaEvent | DeltaEvent | ChatMessageEvent
)


@dataclasses.dataclass
class _ActiveTurnState:
    conversation_id: str
    started_timestamp_ms: int
    client_message_id: str | None
    processing_client_id: str | None
    hermes_turn_id: str | None = None
    inline_messages: dict[str, ChatMessageEvent] = dataclasses.field(
        default_factory=dict
    )
    published_guidance: list[ChatMessageEvent] = dataclasses.field(default_factory=list)
    awaiting_guidance: bool = False
    guidance_ids: set[str] = dataclasses.field(default_factory=set)
    reply: ChatMessageEvent | None = None
    filter_delta: Callable[[str], str] | None = None
    draft_chars: int = 0
    cut_off_draft: str = ""
    emitted_chunks: list[str] = dataclasses.field(default_factory=list)
    pending_chunks: list[str] = dataclasses.field(default_factory=list)
    pending_bytes: int = 0
    last_flush_at: dt.datetime | None = None
    flush_timer: TimerHandle | None = None
    flush_in_progress: bool = False
    stream_sealed: bool = False
    stop_requested: bool = False
    reset_next_delta: bool = False
    last_succeeded_api_call: int = 0
    pending_failure: TurnFailure | None = None
    steps: dict[str, activity.ActivityStep] = dataclasses.field(default_factory=dict)
    next_step_seq: int = 0
    pending_tool_ids_by_name: dict[str, collections.deque[str]] = dataclasses.field(
        default_factory=dict,
    )
    pending_step_events: collections.deque[_StepStreamItem] = dataclasses.field(
        default_factory=collections.deque
    )
    step_drain: asyncio.Lock = dataclasses.field(default_factory=asyncio.Lock)
    published_steps: dict[str, activity.ActivityStep] = dataclasses.field(
        default_factory=dict
    )
    reasoning: _ReasoningStream | None = None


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
    if validated.lower() == inbox_domain.INBOX_CHAT_ID:
        msg = f"conversation_id {inbox_domain.INBOX_CHAT_ID!r} is reserved"
        raise InvalidChatParamsError(msg)
    return validated


def validate_client_message_id(raw: str) -> str:
    return _validate_identifier(raw, "client_message_id")


def validate_message_text(raw: str, *, has_attachments: bool = False) -> str:
    if not has_attachments and not raw.strip():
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
        delta_batch_config: DeltaBatchConfig = _DEFAULT_DELTA_BATCH,
    ) -> None:
        self._dedup_store = deps.dedup_store
        self._dispatcher = deps.dispatcher
        self._event_publisher = deps.event_publisher
        self._messages = deps.messages
        self._clock = deps.clock
        self._flush_scheduler = deps.flush_scheduler
        self._turn_lifecycle_listener = deps.turn_lifecycle_listener
        self._has_active_prompt = deps.has_active_prompt
        self._inbox = deps.inbox
        self._attachments = deps.attachment_store
        self._create_delta_filter = deps.create_delta_filter
        self._delta_batch_config = delta_batch_config
        self._dispatches: dict[str, asyncio.Event] = {}
        self._pending_messages: dict[str, ChatMessageEvent] = {}
        self._submitting: dict[str, ChatMessageEvent] = {}
        self._active_turns: dict[str, _ActiveTurnState] = {}
        self._stopping: set[str] = set()
        self._stopped_turns: dict[str, _ActiveTurnState] = {}
        self._completed_turn_ids: collections.deque[str] = collections.deque(
            maxlen=_COMPLETED_TURN_ID_HISTORY_SIZE,
        )

    async def send_message(
        self,
        message: InboundChatMessage,
        *,
        inbox_card_id: int | None = None,
    ) -> SendMessageResult:
        conversation_id = validate_conversation_id(message.conversation_id)
        client_message_id = validate_client_message_id(message.client_message_id)
        validate_message_text(message.text, has_attachments=bool(message.attachments))
        if not media.fits_message(message.attachments):
            msg = "Invalid attachment or message attachment limit exceeded"
            raise InvalidChatParamsError(msg)

        while (pending := self._dispatches.get(client_message_id)) is not None:
            await pending.wait()
        key = media.user_key(client_message_id)
        previous = (
            self._attachments.lookup(conversation_id, key)
            if message.attachments
            else ()
        )
        now = self._clock()
        self._dedup_store.prune_older_than(now - DEFAULT_DEDUP_RETENTION)

        inserted = self._dedup_store.try_record(
            client_message_id=client_message_id, created_at=now
        )
        if (
            not inserted
            or previous
            or self._messages.contains_client(client_message_id)
        ):
            return SendMessageResult(
                deduplicated=True,
                pending=client_message_id in self._pending_messages,
                attachments=previous,
            )

        saved, event = await self._dispatch_once(message, key, inbox_card_id, now)
        is_pending = False
        if event is not None:
            is_pending = event.pending_kind is not None
            if is_pending:
                self._pending_messages[client_message_id] = event
            await self._event_publisher.publish_message(event)
        return SendMessageResult(
            deduplicated=False,
            attachments=saved,
            pending=is_pending,
        )

    async def _dispatch_once(
        self,
        inbound: InboundChatMessage,
        key: str,
        card_id: int | None,
        now: dt.datetime,
    ) -> tuple[tuple[media.Attachment, ...], ChatMessageEvent | None]:
        client_id = inbound.client_message_id
        self._dispatches[client_id] = asyncio.Event()
        saved: tuple[media.Attachment, ...] = ()
        turn = None
        try:
            saved = await self._save_uploads(inbound, key)
            payload = inbound.follow_up_text
            event = ChatMessageEvent(
                conversation_id=inbound.conversation_id,
                role=MessageRole.USER,
                content=payload or inbound.text,
                timestamp_ms=datetime_to_epoch_ms(now),
                client_message_id=client_id,
                attachments=saved,
                spoken_lines=inbound.spoken_lines,
            )
            self._submitting[client_id] = event
            turn = self._active_turns.get(inbound.conversation_id)
            if turn is not None:
                turn.inline_messages[client_id] = event
            kind = await self._dispatch(inbound, card_id)
            if client_id not in self._submitting:
                return saved, None
            if kind is None:
                accepted = self._messages.save(event)
                if turn is not None:
                    turn.inline_messages[client_id] = accepted
                return saved, accepted
            if turn is not None:
                turn.inline_messages.pop(client_id, None)
            return saved, dataclasses.replace(
                event,
                content=inbound.text if payload is None else payload,
                pending_kind=kind,
            )
        except BaseException:
            if turn is not None:
                turn.inline_messages.pop(client_id, None)
            if self._messages.contains_client(client_id):
                raise
            self._dedup_store.delete(client_id)
            if saved:
                self._attachments.delete(inbound.conversation_id, key)
            raise
        finally:
            self._submitting.pop(client_id, None)
            self._dispatches.pop(client_id).set()

    async def _accept_submission(self, conversation_id: str, client_id: str) -> None:
        event = self._submitting.get(client_id)
        if event is None or event.conversation_id != conversation_id:
            return
        saved = self._messages.save(event)
        turn = self._active_turns.get(conversation_id)
        if turn is not None:
            turn.inline_messages.pop(client_id, None)
        del self._submitting[client_id]
        await self._event_publisher.publish_message(saved)

    async def _save_uploads(
        self, inbound: InboundChatMessage, key: str
    ) -> tuple[media.Attachment, ...]:
        if not inbound.attachments:
            return ()
        return await self._attachments.append(
            inbound.conversation_id, key, inbound.attachments
        )

    async def download_attachment(
        self, attachment_id: str, offset: int
    ) -> media.Chunk | None:
        return await self._attachments.read(attachment_id, offset)

    async def _dispatch(
        self, inbound: InboundChatMessage, card_id: int | None
    ) -> PendingKind | None:
        if card_id is None:
            return await self._dispatcher.dispatch_message(inbound)
        async with self._inbox.reply_to(card_id, inbound.conversation_id) as card:
            return await self._dispatcher.dispatch_message(
                dataclasses.replace(inbound, reply_to=card)
            )

    async def add_spoken_lines(
        self,
        conversation_id: str,
        lines: tuple[talk.SpokenLine, ...],
        *,
        client_message_id: str | None = None,
    ) -> int | None:
        """Add the end of a call to the newest message, a whole call as its own."""
        validate_conversation_id(conversation_id)
        if client_message_id is not None:
            return await self._add_call(conversation_id, lines, client_message_id)
        event = self._messages.append_spoken_lines(conversation_id, lines)
        if event is None:
            return None
        self._messages.keep_untold_talk(conversation_id, lines)
        await self._event_publisher.publish_spoken_lines(event)
        return event.message_id

    async def _add_call(
        self,
        conversation_id: str,
        lines: tuple[talk.SpokenLine, ...],
        client_message_id: str,
    ) -> int | None:
        validate_client_message_id(client_message_id)
        is_retry = self._messages.contains_client(client_message_id)
        call = self._messages.save(
            ChatMessageEvent(
                conversation_id=conversation_id,
                role=MessageRole.USER,
                content="",
                timestamp_ms=self._now_ms(),
                client_message_id=client_message_id,
                spoken_lines=lines,
            )
        )
        if not is_retry:
            self._messages.keep_untold_talk(conversation_id, lines)
            await self._event_publisher.publish_message(call)
            self._turn_lifecycle_listener.on_call_saved(conversation_id)
        return call.message_id

    def take_untold_talk(self, conversation_id: str) -> tuple[talk.SpokenLine, ...]:
        return self._messages.take_untold_talk(conversation_id)

    def pending_messages(self) -> tuple[ChatMessageEvent, ...]:
        return tuple(self._pending_messages.values())

    async def cancel_queued(
        self,
        conversation_id: str,
        client_message_id: str,
        *,
        sender: AuthenticatedSender,
    ) -> bool:
        validate_conversation_id(conversation_id)
        validate_client_message_id(client_message_id)
        event = self._pending_messages.get(client_message_id)
        if (
            event is None
            or event.conversation_id != conversation_id
            or event.pending_kind is not PendingKind.QUEUED
        ):
            return False
        if not await self._dispatcher.cancel_queued(
            conversation_id, client_message_id, sender=sender
        ):
            return False
        await self._discard_pending(client_message_id)
        return True

    async def _discard_pending(self, client_id: str) -> None:
        event = self._pending_messages.pop(client_id, None)
        if event is None:
            return
        if event.attachments:
            self._attachments.delete(event.conversation_id, media.user_key(client_id))
        await self._event_publisher.publish_message(
            dataclasses.replace(
                event, content="", attachments=(), pending_kind=PendingKind.REMOVED
            )
        )

    def _take_pending(
        self, conversation_id: str, client_id: str
    ) -> ChatMessageEvent | None:
        event = self._pending_messages.get(client_id)
        if event is None or event.conversation_id != conversation_id:
            return None
        del self._pending_messages[client_id]
        return dataclasses.replace(
            event, timestamp_ms=self._now_ms(), pending_kind=None
        )

    def on_guidance_injected(
        self,
        conversation_id: str,
        client_ids: tuple[str, ...],
        *,
        turn_id: str | None = None,
    ) -> None:
        turn = self._active_turns.get(conversation_id)
        if turn is None or turn.stop_requested or turn_id in self._completed_turn_ids:
            return
        if turn.awaiting_guidance and turn.client_message_id is not None:
            turn.awaiting_guidance = False
            client_ids = (turn.client_message_id, *client_ids)
        injected: list[ChatMessageEvent] = []
        previous = turn
        for client_id in client_ids:
            pending = self._pending_messages.get(client_id)
            if pending is not None and pending.pending_kind is not PendingKind.STEERING:
                continue
            event = self._take_pending(conversation_id, client_id)
            if event is None:
                inline = previous.inline_messages.pop(client_id, None)
                if inline is None:
                    continue
                event = self._inline_guidance(previous, inline, client_id)
            if turn.stream_sealed:
                turn = self._start_guidance_turn(turn, client_id, turn_id)
            turn.guidance_ids.add(client_id)
            if event is not None:
                injected.append(event)
        self._enqueue_guidance(turn, injected)

    def _inline_guidance(
        self, turn: _ActiveTurnState, event: ChatMessageEvent, client_id: str
    ) -> ChatMessageEvent | None:
        if self._submitting.pop(client_id, None) is not None:
            return dataclasses.replace(event, timestamp_ms=self._now_ms())
        if turn.stream_sealed:
            return None
        return dataclasses.replace(event, is_update=True)

    def _enqueue_guidance(
        self, turn: _ActiveTurnState, messages: list[ChatMessageEvent]
    ) -> None:
        if not messages:
            return
        self._close_reasoning(turn)
        steps = tuple(turn.steps.values())
        if draft := self._take_draft(turn):
            unfinished = self._save_unfinished_reply(turn, draft, steps)
            self._enqueue_step_stream_item(turn, unfinished)
            steps = ()
        messages[0] = dataclasses.replace(messages[0], steps=steps)
        turn.steps.clear()
        turn.pending_tool_ids_by_name.clear()
        if len(messages) <= 1 or any(
            item.attachments or item.is_update for item in messages
        ):
            for item in messages:
                self._enqueue_step_stream_item(turn, self._messages.save(item))
            return
        merged = dataclasses.replace(
            messages[0],
            content="\n".join(item.content for item in messages),
            merged_client_message_ids=tuple(
                item.client_message_id
                for item in messages[1:]
                if item.client_message_id is not None
            ),
            steering_lines=tuple(
                item.content.count("\n") + 1 for item in messages[:-1]
            ),
            spoken_lines=talk.merge(
                (item.content, item.spoken_lines) for item in messages
            ),
        )
        self._enqueue_step_stream_item(turn, self._messages.save(merged))

    def _start_guidance_turn(
        self, previous: _ActiveTurnState, client_id: str, turn_id: str | None
    ) -> _ActiveTurnState:
        turn = _ActiveTurnState(
            conversation_id=previous.conversation_id,
            started_timestamp_ms=self._now_ms(),
            client_message_id=client_id,
            processing_client_id=previous.processing_client_id,
            hermes_turn_id=turn_id,
        )
        self._active_turns[turn.conversation_id] = turn
        self._flush_scheduler.schedule_soon(lambda: self._publish_start(turn))
        return turn

    def on_guidance_queued(self, conversation_id: str, client_id: str) -> None:
        turn = self._active_turns.get(conversation_id)
        if turn is not None and turn.client_message_id == client_id:
            return
        pending = self._pending_messages.get(client_id)
        if pending is None or pending.conversation_id != conversation_id:
            return
        self._pending_messages[client_id] = dataclasses.replace(
            pending, pending_kind=PendingKind.DEFERRED_STEER
        )

    async def stop_turn(
        self,
        conversation_id: str,
        *,
        sender: AuthenticatedSender,
    ) -> bool:
        validate_conversation_id(conversation_id)
        turn = self._active_turns.get(conversation_id)
        if turn is None:
            stopped = await self._dispatcher.stop_conversation(
                conversation_id,
                sender=sender,
            )
            if stopped:
                await self._settle_pending(conversation_id, TurnStatus.STOPPED)
            return stopped

        prior_stop_requested = turn.stop_requested
        prior_sealed = turn.stream_sealed
        turn.stop_requested = True
        self._stopping.add(conversation_id)
        self._stopped_turns[conversation_id] = turn
        self._seal_turn_stream(turn)

        try:
            await self._dispatcher.stop_conversation(
                conversation_id,
                sender=sender,
            )
        except Exception:
            turn.stop_requested = prior_stop_requested
            turn.stream_sealed = prior_sealed
            if not prior_stop_requested:
                self._stopping.discard(conversation_id)
            raise
        return True

    def is_submitting(self, client_message_id: str) -> bool:
        return client_message_id in self._submitting

    def has_active_turn(self, conversation_id: str) -> bool:
        return conversation_id in self._active_turns

    def has_queued_messages(self, conversation_id: str) -> bool:
        return any(
            event.conversation_id == conversation_id
            and event.pending_kind in {PendingKind.QUEUED, PendingKind.DEFERRED_STEER}
            for event in self._pending_messages.values()
        )

    def is_stopping(self, conversation_id: str) -> bool:
        return conversation_id in self._stopping

    def is_stop_requested(self, conversation_id: str) -> bool:
        turn = self._active_turns.get(conversation_id)
        return turn is not None and turn.stop_requested

    def stream_snapshot(self, conversation_id: str) -> DeltaEvent | None:
        turn = self._active_turns.get(conversation_id)
        if turn is None or turn.stream_sealed:
            return None
        return DeltaEvent(conversation_id, "".join(turn.emitted_chunks), reset=True)

    def snapshot_active_turns(self) -> tuple[ActiveTurnSnapshot, ...]:
        return tuple(
            ActiveTurnSnapshot(
                conversation_id=turn.conversation_id,
                client_message_id=turn.client_message_id,
                accumulated_text="".join(turn.emitted_chunks),
                steps=tuple(turn.published_steps.values()),
                guidance=tuple(turn.published_guidance),
            )
            for turn in self._active_turns.values()
            if turn.reply is None and not turn.stop_requested
        )

    def clear_conversation_state(self, conversation_id: str) -> None:
        for client_id, event in tuple(self._pending_messages.items()):
            if event.conversation_id == conversation_id:
                del self._pending_messages[client_id]
        self._stopped_turns.pop(conversation_id, None)
        self._attachments.delete(conversation_id)

    def close(self) -> None:
        for turn in self._active_turns.values():
            self._cancel_flush_timer(turn)
        self._active_turns.clear()
        self._stopping.clear()
        self._stopped_turns.clear()
        self._pending_messages.clear()

    async def on_turn_started(
        self,
        conversation_id: str,
        *,
        client_message_id: str | None = None,
    ) -> None:
        previous = self._active_turns.get(conversation_id)
        if previous is not None:
            await self._keep_unfinished_reply(previous)

        turn = _ActiveTurnState(
            conversation_id=conversation_id,
            started_timestamp_ms=self._now_ms(),
            client_message_id=client_message_id,
            processing_client_id=client_message_id,
        )
        self._active_turns[conversation_id] = turn
        self._stopping.discard(conversation_id)
        if client_message_id is not None:
            await self._admit_turn_message(turn, client_message_id)
        await self._publish_start(turn)
        self._turn_lifecycle_listener.on_turn_started(conversation_id)

    async def _admit_turn_message(
        self, turn: _ActiveTurnState, client_message_id: str
    ) -> None:
        await self._accept_submission(turn.conversation_id, client_message_id)
        waiting = self._pending_messages.get(client_message_id)
        if waiting is None or waiting.conversation_id != turn.conversation_id:
            return
        if waiting.pending_kind is not PendingKind.QUEUED:
            self._pending_messages[client_message_id] = dataclasses.replace(
                waiting, pending_kind=PendingKind.STEERING
            )
            turn.awaiting_guidance = True
            return
        pending = self._take_pending(turn.conversation_id, client_message_id)
        if pending is not None:
            await self._event_publisher.publish_message(self._messages.save(pending))

    async def _publish_start(self, turn: _ActiveTurnState) -> None:
        if self._active_turns.get(turn.conversation_id) is not turn:
            return
        await self._event_publisher.publish_turn(
            TurnEvent(
                conversation_id=turn.conversation_id,
                status=TurnStatus.STARTED,
                client_message_id=turn.client_message_id,
            ),
        )

    def on_stream_delta(
        self,
        conversation_id: str,
        delta: str,
        *,
        turn_id: str | None = None,
    ) -> None:
        turn = self._resolve_active_turn_for_hook(
            conversation_id,
            turn_id=turn_id,
        )
        if turn is None or turn.stream_sealed:
            return

        self._close_reasoning(turn)
        if turn.filter_delta is None:
            turn.filter_delta = self._create_delta_filter()
        delta = turn.filter_delta(delta)
        if not delta:
            return
        turn.cut_off_draft = ""
        turn.pending_chunks.append(delta)
        turn.pending_bytes += len(delta.encode("utf-8"))
        turn.draft_chars += len(delta)
        if self._is_holding_draft(turn):
            return

        if turn.pending_bytes >= self._delta_batch_config.max_bytes:
            self._cancel_flush_timer(turn)
            if not turn.flush_in_progress:
                self._flush_scheduler.schedule_soon(
                    lambda: self._drain_pending_deltas(turn),
                )
            return

        if turn.flush_timer is None and not turn.flush_in_progress:
            self._arm_flush_timer(turn)

    def on_reasoning_delta(
        self,
        conversation_id: str,
        delta: str,
        *,
        turn_id: str | None = None,
        iteration: int | None = None,
    ) -> None:
        turn = self._resolve_active_turn_for_hook(conversation_id, turn_id=turn_id)
        if turn is None or turn.stream_sealed:
            return
        reasoning = self._reasoning_for_iteration(turn, iteration)
        if reasoning is None:
            return
        reasoning.pending_chunks.append(delta)
        reasoning.pending_bytes += len(delta.encode("utf-8"))
        if reasoning.pending_bytes >= self._delta_batch_config.max_bytes:
            self._flush_reasoning(turn, reasoning)
        elif reasoning.flush_timer is None:
            self._arm_reasoning_timer(turn, reasoning)

    def on_interim_message(
        self,
        conversation_id: str,
        text: str,
        *,
        turn_id: str | None = None,
    ) -> None:
        turn = self._resolve_active_turn_for_hook(
            conversation_id,
            turn_id=turn_id,
        )
        if turn is None or turn.stream_sealed:
            return

        self._close_reasoning(turn)
        self._discard_stream_buffer_for_interim(turn)
        step_id = _next_turn_step_id(turn, prefix="thought")
        step = activity.ActivityStep(
            step_id=step_id,
            kind=activity.StepKind.THOUGHT,
            status=activity.StepStatus.COMPLETED,
            text=activity.truncate_utf8_text(text.strip()),
        )
        self._record_and_enqueue_step(turn, step)

    def on_tool_start(
        self,
        conversation_id: str,
        tool_start: activity.ToolStartInput,
    ) -> None:
        turn = self._resolve_active_turn_for_hook(
            conversation_id,
            turn_id=tool_start.turn_id,
        )
        if turn is None or turn.stream_sealed:
            return

        self._close_reasoning(turn)
        self._discard_stream_buffer_for_interim(turn)
        step_id = _resolve_tool_start_step_id(
            turn,
            tool_name=tool_start.tool_name,
            tool_call_id=tool_start.tool_call_id,
        )
        existing = turn.steps.get(step_id)
        if existing is not None and existing.status is not activity.StepStatus.RUNNING:
            return

        step = activity.ActivityStep(
            step_id=step_id,
            kind=activity.StepKind.TOOL,
            status=activity.StepStatus.RUNNING,
            tool_name=tool_start.tool_name,
            arguments=tool_start.arguments,
        )
        self._record_and_enqueue_step(turn, step)

    def on_tool_finish(
        self,
        conversation_id: str,
        tool_finish: activity.ToolFinishInput,
    ) -> None:
        turn = self._resolve_active_turn_for_hook(
            conversation_id,
            turn_id=tool_finish.turn_id,
        )
        if turn is None or turn.stream_sealed:
            self._finish_stopped_step(conversation_id, tool_finish)
            return

        for step in _finish_tool_steps(turn, tool_finish):
            self._record_and_enqueue_step(turn, step)

    def _finish_stopped_step(
        self, conversation_id: str, tool_finish: activity.ToolFinishInput
    ) -> None:
        # Hermes ends a stopped turn before the tools that were still running.
        turn = self._stopped_turns.get(conversation_id)
        if (
            turn is None
            or turn.hermes_turn_id is None
            or turn.hermes_turn_id != tool_finish.turn_id
        ):
            return
        finished = _finish_tool_steps(turn, tool_finish)
        if any(step.step_id not in turn.steps for step in finished):
            return
        turn.steps.update((step.step_id, step) for step in finished)
        if turn.reply is not None:
            self._flush_scheduler.schedule_soon(lambda: self._correct_steps(turn))

    async def _correct_steps(self, turn: _ActiveTurnState) -> None:
        conversation_id = turn.conversation_id
        reply = turn.reply
        if (
            reply is None
            or not reply.is_unfinished
            or self._stopped_turns.get(conversation_id) is not turn
        ):
            return
        steps = tuple(_stop_step(step) for step in turn.steps.values())
        if steps == reply.steps:
            return
        turn.reply = self._messages.save(
            dataclasses.replace(reply, steps=steps, is_update=True)
        )
        self._forget_settled_turn(turn)
        # The app would take it for the end of a turn that runs by now. It gets the
        # change when it next compares its history.
        if conversation_id not in self._active_turns:
            await self._event_publisher.publish_message(turn.reply)

    def _forget_settled_turn(self, turn: _ActiveTurnState) -> None:
        saved = () if turn.reply is None else turn.reply.steps
        if saved == tuple(turn.steps.values()):
            self._stopped_turns.pop(turn.conversation_id, None)

    def on_stream_end(
        self,
        conversation_id: str,
        *,
        finished: bool,
        error: str | None = None,
        turn_id: str | None = None,
        iteration: int | None = None,
    ) -> None:
        turn = self._resolve_active_turn_for_hook(
            conversation_id,
            turn_id=turn_id,
        )
        if turn is None or turn.stop_requested:
            return

        normalized_error = activity.normalize_error_message(error)
        if finished and normalized_error is None:
            self._clear_stream_failure_if_superseded(turn, iteration)
            return

        if iteration is not None and iteration <= turn.last_succeeded_api_call:
            return

        self._discard_stream_buffer_for_retry(turn)
        if not _should_record_stream_failure(turn.pending_failure, iteration):
            return
        turn.pending_failure = TurnFailure(
            source=TurnFailureSource.STREAM_END_ERROR,
            message=normalized_error or DEFAULT_STREAM_ERROR_MESSAGE,
            turn_id=turn_id,
            api_call_count=iteration,
        )

    def on_api_request_error(
        self,
        conversation_id: str,
        failure: TurnFailure,
    ) -> None:
        turn = self._resolve_active_turn_for_hook(
            conversation_id,
            turn_id=failure.turn_id,
        )
        if turn is None or turn.stop_requested:
            return
        if (
            failure.api_call_count is not None
            and failure.api_call_count <= turn.last_succeeded_api_call
        ):
            return
        turn.pending_failure = failure

    def on_api_request_succeeded(
        self,
        conversation_id: str,
        *,
        turn_id: str | None = None,
        api_call_count: int | None = None,
    ) -> None:
        turn = self._resolve_active_turn_for_hook(
            conversation_id,
            turn_id=turn_id,
        )
        if turn is None:
            return
        self._close_reasoning(turn)
        if api_call_count is not None and api_call_count > turn.last_succeeded_api_call:
            turn.last_succeeded_api_call = api_call_count
        if _failure_superseded_by_success(turn.pending_failure, api_call_count):
            turn.pending_failure = None

    def _showing_progress(self, turn: _ActiveTurnState) -> bool:
        return self._has_active_prompt(turn.conversation_id) or any(
            step.status is activity.StepStatus.RUNNING for step in turn.steps.values()
        )

    async def on_status(self, conversation_id: str, content: str) -> str:
        turn = self._active_turns.get(conversation_id)
        timestamp = self._now_ms()
        step = activity.ActivityStep(
            step_id=(
                f"status-{timestamp}"
                if turn is None
                else _next_turn_step_id(turn, prefix="status")
            ),
            kind=activity.StepKind.STATUS,
            status=activity.StepStatus.COMPLETED,
            text=activity.truncate_utf8_text(content.strip()),
        )
        if turn is not None and not turn.stream_sealed:
            self._record_and_enqueue_step(turn, step)
        elif turn is None or not turn.stop_requested:
            await self._event_publisher.publish_message(
                ChatMessageEvent(
                    conversation_id,
                    MessageRole.ASSISTANT,
                    "",
                    timestamp,
                    steps=(step,),
                )
            )
        return step.step_id

    async def on_assistant_reply(
        self,
        conversation_id: str,
        content: str,
        *,
        reply_to_client_message_id: str | None = None,
        is_interim: bool = False,
    ) -> str:
        if is_interim:
            return f"interim-{self._now_ms()}"

        if reply_to_client_message_id is not None:
            await self._accept_submission(conversation_id, reply_to_client_message_id)
        turn = self._active_turns.get(conversation_id)
        if turn and reply_to_client_message_id is None and self._showing_progress(turn):
            return f"progress-{self._now_ms()}"
        if turn and reply_to_client_message_id not in (
            turn.client_message_id,
            turn.processing_client_id,
            *turn.guidance_ids,
        ):
            turn = None
        steps = await self._finish_activity(turn)
        reply = self._messages.save(
            ChatMessageEvent(
                conversation_id,
                MessageRole.ASSISTANT,
                content,
                self._now_ms(),
                is_failure=turn is not None and turn.pending_failure is not None,
                steps=steps,
            )
        )
        return await self._deliver_reply(turn, reply)

    async def _finish_activity(
        self, turn: _ActiveTurnState | None
    ) -> tuple[activity.ActivityStep, ...]:
        if turn is None or turn.reply is not None:
            return ()
        self._seal_turn_stream(turn)
        await self._drain_pending_step_events(turn)
        return tuple(turn.steps.values())

    async def _keep_unfinished_reply(self, turn: _ActiveTurnState) -> None:
        steps = tuple(_stop_step(step) for step in await self._finish_activity(turn))
        draft = self._take_draft(turn)
        has_activity = any(step.kind is not activity.StepKind.STATUS for step in steps)
        if turn.reply is not None or not (draft or has_activity):
            return
        await self._deliver_reply(turn, self._save_unfinished_reply(turn, draft, steps))

    def _save_unfinished_reply(
        self,
        turn: _ActiveTurnState,
        draft: str,
        steps: tuple[activity.ActivityStep, ...],
    ) -> ChatMessageEvent:
        return self._messages.save(
            ChatMessageEvent(
                turn.conversation_id,
                MessageRole.ASSISTANT,
                draft,
                self._now_ms(),
                is_unfinished=True,
                steps=steps,
            )
        )

    async def _deliver_reply(
        self, turn: _ActiveTurnState | None, reply: ChatMessageEvent
    ) -> str:
        if turn is not None:
            turn.reply = reply
        await self._event_publisher.publish_message(reply)
        return str(reply.message_id)

    async def on_assistant_attachment(
        self, conversation_id: str, upload: media.Upload, *, caption: str
    ) -> str:
        validate_conversation_id(conversation_id)
        validate_message_text(caption, has_attachments=True)
        turn = self._active_turns.get(conversation_id)
        reply = turn.reply if turn else None
        if reply is None:
            reply = ChatMessageEvent(
                conversation_id,
                MessageRole.ASSISTANT,
                caption,
                self._now_ms(),
                steps=await self._finish_activity(turn),
            )
        key = (
            media.assistant_key(reply.attachments[0].id) if reply.attachments else None
        )
        saved = await self._attachments.append(conversation_id, key, (upload,))
        updated = self._messages.save(
            dataclasses.replace(
                reply,
                attachments=saved,
                is_update=reply.message_id is not None,
            )
        )
        return await self._deliver_reply(turn, updated)

    async def on_turn_completed(
        self,
        conversation_id: str,
        status: TurnStatus,
        *,
        client_message_id: str | None = None,
    ) -> None:
        turn = self._active_turns.get(conversation_id)
        if turn is not None:
            if (
                client_message_id is not None
                and turn.processing_client_id is not None
                and turn.processing_client_id != client_message_id
            ):
                return
            del self._active_turns[conversation_id]
            self._seal_turn_stream(turn)
            await self._drain_pending_step_events(turn)
        effective_status, effective_error = _resolve_completion_outcome(turn, status)

        if turn is not None:
            client_message_id = turn.client_message_id
            if effective_status is TurnStatus.STOPPED:
                await self._keep_unfinished_reply(turn)
                self._forget_settled_turn(turn)
        unconfirmed = await self._settle_pending(conversation_id, effective_status)
        if unconfirmed is not None:
            effective_status = TurnStatus.FAILED
            effective_error = (
                effective_error or "Hermes could not confirm delivery of your guidance."
            )
            client_message_id = unconfirmed
        await self._event_publisher.publish_turn(
            TurnEvent(
                conversation_id=conversation_id,
                status=effective_status,
                client_message_id=client_message_id,
                error=effective_error,
            ),
        )
        self._stopping.discard(conversation_id)
        self._turn_lifecycle_listener.on_turn_completed(conversation_id)

    async def _settle_pending(
        self, conversation_id: str, status: TurnStatus
    ) -> str | None:
        unconfirmed = None
        for client_id, event in tuple(self._pending_messages.items()):
            if event.conversation_id != conversation_id:
                continue
            if status is TurnStatus.STOPPED:
                await self._discard_pending(client_id)
            elif event.pending_kind is PendingKind.STEERING:
                unconfirmed = client_id
                self._pending_messages.pop(client_id, None)
                await self._event_publisher.publish_message(
                    dataclasses.replace(event, pending_kind=None)
                )
        return unconfirmed

    def _is_holding_draft(self, turn: _ActiveTurnState) -> bool:
        # Hermes streams the line a model writes before a tool call exactly like a
        # reply, so a short draft stays hidden until it outgrows such a line.
        return turn.draft_chars <= self._delta_batch_config.reply_hold_chars

    def _has_drainable_deltas(self, turn: _ActiveTurnState) -> bool:
        return (
            self._active_turns.get(turn.conversation_id) is turn
            and not turn.stream_sealed
            and not self._is_holding_draft(turn)
            and bool(turn.pending_chunks)
        )

    async def _drain_pending_deltas(self, turn: _ActiveTurnState) -> None:
        if turn.flush_in_progress:
            return
        turn.flush_timer = None
        turn.flush_in_progress = True
        try:
            while self._has_drainable_deltas(turn):
                if turn.pending_step_events or turn.step_drain.locked():
                    await self._drain_pending_step_events(turn)
                    continue
                batch = "".join(turn.pending_chunks)
                turn.pending_chunks.clear()
                turn.pending_bytes = 0
                reset = turn.reset_next_delta
                turn.reset_next_delta = False
                if reset:
                    turn.emitted_chunks.clear()
                turn.emitted_chunks.append(batch)
                turn.last_flush_at = self._clock()
                await self._event_publisher.publish_delta(
                    DeltaEvent(
                        conversation_id=turn.conversation_id,
                        delta=batch,
                        reset=reset,
                    ),
                )
                if not self._has_drainable_deltas(turn):
                    return
                if turn.pending_bytes < self._delta_batch_config.max_bytes:
                    self._arm_flush_timer(turn)
                    return
        finally:
            turn.flush_in_progress = False

    def _record_and_enqueue_step(
        self, turn: _ActiveTurnState, step: activity.ActivityStep
    ) -> None:
        turn.steps[step.step_id] = step
        self._enqueue_step_stream_item(
            turn,
            activity.StepEvent(conversation_id=turn.conversation_id, step=step),
        )

    def _reasoning_for_iteration(
        self, turn: _ActiveTurnState, iteration: int | None
    ) -> _ReasoningStream | None:
        current = turn.reasoning
        if current is not None:
            if _is_stale_reasoning(current, iteration):
                return None
            if _continues_reasoning(current, iteration):
                return current
            self._close_reasoning(turn)
        turn.reasoning = _ReasoningStream(
            step_id=_next_turn_step_id(turn, prefix="reasoning"),
            iteration=iteration,
            started_ms=self._now_ms(),
        )
        return turn.reasoning

    def _arm_reasoning_timer(
        self, turn: _ActiveTurnState, reasoning: _ReasoningStream
    ) -> None:
        delay = self._flush_delay(reasoning.last_flush_at)

        async def _flush() -> None:
            reasoning.flush_timer = None
            if not turn.stream_sealed:
                self._flush_reasoning(turn, reasoning)

        reasoning.flush_timer = self._flush_scheduler.schedule_later(
            delay.total_seconds(), _flush
        )

    def _flush_reasoning(
        self, turn: _ActiveTurnState, reasoning: _ReasoningStream
    ) -> None:
        if reasoning.flush_timer is not None:
            reasoning.flush_timer.cancel()
            reasoning.flush_timer = None
        if not reasoning.pending_chunks:
            return
        batch = "".join(reasoning.pending_chunks)
        reasoning.pending_chunks.clear()
        reasoning.pending_bytes = 0
        reasoning.last_flush_at = self._clock()
        if reasoning.truncated:
            return
        existing = turn.steps.get(reasoning.step_id)
        previous = "" if existing is None or existing.text is None else existing.text
        combined = previous + batch
        text = activity.truncate_utf8_text(combined)
        reasoning.truncated = text != combined
        if existing is None or not text.startswith(previous):
            self._record_and_enqueue_step(turn, _reasoning_step(reasoning, text))
            return
        step = dataclasses.replace(existing, text=text)
        turn.steps[step.step_id] = step
        self._enqueue_step_stream_item(
            turn,
            activity.StepDeltaEvent(
                conversation_id=turn.conversation_id,
                step=step,
                delta=text[len(previous) :],
            ),
        )

    def _close_reasoning(self, turn: _ActiveTurnState) -> None:
        reasoning = turn.reasoning
        if reasoning is None or not reasoning.is_open:
            return
        reasoning.duration_ms = max(0, self._now_ms() - reasoning.started_ms)
        self._flush_reasoning(turn, reasoning)
        existing = turn.steps.get(reasoning.step_id)
        if existing is None or existing.status is activity.StepStatus.COMPLETED:
            return
        self._record_and_enqueue_step(
            turn, _reasoning_step(reasoning, existing.text or "")
        )

    def _enqueue_step_stream_item(
        self,
        turn: _ActiveTurnState,
        item: _StepStreamItem,
    ) -> None:
        turn.pending_step_events.append(item)
        if not turn.step_drain.locked() and len(turn.pending_step_events) == 1:
            self._flush_scheduler.schedule_soon(
                lambda: self._drain_pending_step_events(turn),
            )

    async def _drain_pending_step_events(self, turn: _ActiveTurnState) -> None:
        async with turn.step_drain:
            while turn.pending_step_events:
                item = turn.pending_step_events.popleft()
                if isinstance(item, ChatMessageEvent):
                    turn.published_steps.clear()
                    turn.published_guidance.append(item)
                    await self._event_publisher.publish_message(item)
                elif turn.stop_requested:
                    continue
                elif isinstance(item, DeltaEvent):
                    await self._event_publisher.publish_delta(item)
                elif isinstance(item, activity.StepDeltaEvent):
                    turn.published_steps[item.step.step_id] = item.step
                    await self._event_publisher.publish_step_delta(item)
                else:
                    turn.published_steps[item.step.step_id] = item.step
                    await self._event_publisher.publish_step(item)

    def _arm_flush_timer(self, turn: _ActiveTurnState) -> None:
        delay = self._flush_delay(turn.last_flush_at if turn.emitted_chunks else None)
        turn.flush_timer = self._flush_scheduler.schedule_later(
            delay.total_seconds(),
            lambda: self._drain_pending_deltas(turn),
        )

    def _flush_delay(self, last_flush_at: dt.datetime | None) -> dt.timedelta:
        if last_flush_at is None:
            return dt.timedelta()
        elapsed = max(dt.timedelta(), self._clock() - last_flush_at)
        return max(dt.timedelta(), self._delta_batch_config.interval - elapsed)

    def _resolve_active_turn_for_hook(
        self,
        conversation_id: str,
        *,
        turn_id: str | None,
    ) -> _ActiveTurnState | None:
        if turn_id is not None and turn_id in self._completed_turn_ids:
            return None
        turn = self._active_turns.get(conversation_id)
        if turn is None or turn_id is None:
            return turn
        if turn.hermes_turn_id is None:
            turn.hermes_turn_id = turn_id
        elif turn.hermes_turn_id != turn_id:
            return None
        return turn

    def _take_draft(self, turn: _ActiveTurnState) -> str:
        self._discard_stream_buffer_for_retry(turn)
        draft = turn.cut_off_draft
        turn.cut_off_draft = ""
        return draft.strip()

    def _discard_stream_buffer_for_retry(self, turn: _ActiveTurnState) -> None:
        if draft := "".join((*turn.emitted_chunks, *turn.pending_chunks)):
            turn.cut_off_draft = draft
        self._clear_pending_draft(turn)
        if turn.emitted_chunks:
            turn.emitted_chunks.clear()
            turn.reset_next_delta = True

    def _discard_stream_buffer_for_interim(self, turn: _ActiveTurnState) -> None:
        self._clear_pending_draft(turn)
        turn.cut_off_draft = ""
        if not turn.emitted_chunks and not turn.reset_next_delta:
            return
        turn.emitted_chunks.clear()
        turn.reset_next_delta = False
        self._enqueue_step_stream_item(
            turn,
            DeltaEvent(
                conversation_id=turn.conversation_id,
                delta="",
                reset=True,
            ),
        )

    def _clear_pending_draft(self, turn: _ActiveTurnState) -> None:
        self._cancel_flush_timer(turn)
        turn.filter_delta = None
        turn.pending_chunks.clear()
        turn.pending_bytes = 0
        turn.draft_chars = 0

    def _clear_stream_failure_if_superseded(
        self,
        turn: _ActiveTurnState,
        iteration: int | None,
    ) -> None:
        pending = turn.pending_failure
        if pending is None or pending.source is not TurnFailureSource.STREAM_END_ERROR:
            return
        if _failure_superseded_by_success(pending, iteration):
            turn.pending_failure = None

    def _seal_turn_stream(self, turn: _ActiveTurnState) -> None:
        self._close_reasoning(turn)
        turn.stream_sealed = True
        self._cancel_flush_timer(turn)
        if (
            turn.hermes_turn_id is not None
            and turn.hermes_turn_id not in self._completed_turn_ids
        ):
            self._completed_turn_ids.append(turn.hermes_turn_id)

    def _cancel_flush_timer(self, turn: _ActiveTurnState) -> None:
        if turn.flush_timer is not None:
            turn.flush_timer.cancel()
            turn.flush_timer = None

    def _now_ms(self) -> int:
        return datetime_to_epoch_ms(self._clock())


def _stop_step(step: activity.ActivityStep) -> activity.ActivityStep:
    if step.status is not activity.StepStatus.RUNNING:
        return step
    return dataclasses.replace(
        step, status=activity.StepStatus.FAILED, error=STOPPED_STEP_ERROR
    )


def _next_turn_step_id(turn: _ActiveTurnState, *, prefix: str) -> str:
    turn.next_step_seq += 1
    turn_scope = turn.hermes_turn_id or f"t{turn.started_timestamp_ms}"
    return f"{prefix}-{turn_scope}-{turn.next_step_seq}"


def _is_stale_reasoning(current: _ReasoningStream, iteration: int | None) -> bool:
    return (
        iteration is not None
        and current.iteration is not None
        and iteration < current.iteration
    )


def _continues_reasoning(current: _ReasoningStream, iteration: int | None) -> bool:
    if iteration is None or current.iteration is None:
        return current.is_open
    return iteration == current.iteration


def _reasoning_step(reasoning: _ReasoningStream, text: str) -> activity.ActivityStep:
    return activity.ActivityStep(
        step_id=reasoning.step_id,
        kind=activity.StepKind.THOUGHT,
        status=(
            activity.StepStatus.RUNNING
            if reasoning.is_open
            else activity.StepStatus.COMPLETED
        ),
        duration_ms=reasoning.duration_ms,
        text=text,
    )


def _resolve_tool_start_step_id(
    turn: _ActiveTurnState,
    *,
    tool_name: str,
    tool_call_id: str | None,
) -> str:
    if tool_call_id is not None:
        return tool_call_id
    step_id = _next_turn_step_id(turn, prefix="tool")
    turn.pending_tool_ids_by_name.setdefault(tool_name, collections.deque()).append(
        step_id,
    )
    return step_id


def _resolve_tool_finish_step_id(
    turn: _ActiveTurnState,
    *,
    tool_name: str,
    tool_call_id: str | None,
) -> str:
    if tool_call_id is not None:
        return tool_call_id
    pending_ids = turn.pending_tool_ids_by_name.get(tool_name)
    if pending_ids is not None and pending_ids:
        return pending_ids.popleft()
    return _next_turn_step_id(turn, prefix="tool")


def _build_finished_tool_step(
    turn: _ActiveTurnState,
    tool_finish: activity.ToolFinishInput,
) -> activity.ActivityStep:
    step_id = _resolve_tool_finish_step_id(
        turn,
        tool_name=tool_finish.tool_name,
        tool_call_id=tool_finish.tool_call_id,
    )
    status = (
        activity.StepStatus.FAILED
        if tool_finish.failed
        else activity.StepStatus.COMPLETED
    )
    return activity.ActivityStep(
        step_id=step_id,
        kind=activity.StepKind.TOOL,
        status=status,
        duration_ms=tool_finish.duration_ms,
        tool_name=tool_finish.tool_name,
        arguments=tool_finish.arguments,
        result=tool_finish.result,
        error=activity.normalize_error_message(tool_finish.error),
    )


def _finish_tool_steps(
    turn: _ActiveTurnState,
    tool_finish: activity.ToolFinishInput,
) -> list[activity.ActivityStep]:
    finished = _build_finished_tool_step(turn, tool_finish)
    if tool_finish.tool_name != activity.SCRIPT_TOOL_NAME:
        return [finished]
    # Hermes tells when a script starts a tool, but not when that tool finishes.
    pending_ids = set(
        itertools.chain.from_iterable(turn.pending_tool_ids_by_name.values())
    )
    turn.pending_tool_ids_by_name.clear()
    started = [step for step in turn.steps.values() if step.step_id in pending_ids]
    settled = [
        dataclasses.replace(step, status=activity.StepStatus.COMPLETED)
        for step in started
    ]
    reported = tool_finish.script_tools_finished
    if tool_finish.failed and (reported is None or reported < len(started)):
        # A script runs its tools one after another, so only its last is cut off.
        settled[-1:] = map(_stop_step, started[-1:])
    return [*settled, finished]


def _failure_superseded_by_success(
    pending: TurnFailure | None,
    succeeded_call: int | None,
) -> bool:
    if pending is None:
        return False
    if succeeded_call is None or pending.api_call_count is None:
        return True
    return pending.api_call_count <= succeeded_call


def _should_record_stream_failure(
    existing: TurnFailure | None,
    iteration: int | None,
) -> bool:
    if existing is None or existing.source is not TurnFailureSource.API_REQUEST_ERROR:
        return True
    if iteration is None or existing.api_call_count is None:
        return False
    return iteration > existing.api_call_count


def _resolve_completion_outcome(
    turn: _ActiveTurnState | None,
    status: TurnStatus,
) -> tuple[TurnStatus, str | None]:
    if status is TurnStatus.STOPPED or (
        turn is not None and turn.stop_requested and status is TurnStatus.FINISHED
    ):
        return TurnStatus.STOPPED, None

    pending_error = (
        turn.pending_failure.message
        if turn is not None and turn.pending_failure is not None
        else None
    )
    if status is TurnStatus.FAILED or pending_error is not None:
        return TurnStatus.FAILED, pending_error

    return status, None
