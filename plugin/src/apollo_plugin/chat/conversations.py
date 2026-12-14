from __future__ import annotations

import asyncio
import dataclasses
import datetime as dt
import enum
import re
import unicodedata
import weakref
from typing import TYPE_CHECKING, Protocol

from apollo_plugin.chat import domain as chat_domain

if TYPE_CHECKING:
    from collections.abc import Awaitable, Callable

MAX_TITLE_LENGTH = 100
MAX_PREVIEW_LENGTH = 160
_MAX_TOPIC_LENGTH = 500
_GREETING = re.compile(r"(?:hi|hey|hello)(?: there| hermes)?[\s!.,?]*", re.IGNORECASE)
DEFAULT_TITLE_POLL_INTERVAL = dt.timedelta(seconds=1)
DEFAULT_TITLE_POST_TURN_WINDOW = dt.timedelta(minutes=1)
MAX_TITLE_POST_TURN_INTERVAL = dt.timedelta(seconds=8)

_WHITESPACE_RUN_PATTERN = re.compile(r"\s+")
_INVISIBLE_TITLE_CHARS = frozenset(
    {
        "\u200b",
        "\u200c",
        "\u200d",
        "\u200e",
        "\u200f",
        "\u202a",
        "\u202b",
        "\u202c",
        "\u202d",
        "\u202e",
        "\u2060",
        "\u2066",
        "\u2067",
        "\u2068",
        "\u2069",
        "\ufeff",
    },
)


class TitleSource(enum.StrEnum):
    DERIVED = "derived"
    LLM = "llm"
    USER = "user"


class ConversationEventAction(enum.StrEnum):
    CREATED = "created"
    UPDATED = "updated"
    DELETED = "deleted"


class ConversationNotFoundError(chat_domain.ChatError):
    pass


class ConversationConflictError(chat_domain.ChatError):
    pass


@dataclasses.dataclass(frozen=True)
class ConversationSummary:
    conversation_id: str
    title: str | None
    title_source: TitleSource | None
    latest_message_id: int | None
    created_at_ms: int
    updated_at_ms: int
    latest_message_preview: str | None = dataclasses.field(default=None, repr=False)
    last_read_message_id: int | None = None
    emoji: str | None = None


def message_preview(content: str) -> str:
    text = _WHITESPACE_RUN_PATTERN.sub(" ", content).strip()
    if len(text) <= MAX_PREVIEW_LENGTH:
        return text
    return f"{text[: MAX_PREVIEW_LENGTH - 1].rstrip()}…"


@dataclasses.dataclass(frozen=True)
class ConversationEvent:
    conversation_id: str
    action: ConversationEventAction
    timestamp_ms: int
    title: str | None = None
    title_source: TitleSource | None = None
    latest_message_id: int | None = None
    created_at_ms: int | None = None
    updated_at_ms: int | None = None
    emoji: str | None = None


@dataclasses.dataclass(frozen=True)
class RenameConversationRequest:
    conversation_id: str
    title: str


@dataclasses.dataclass(frozen=True)
class RenameConversationResult:
    conversation_id: str
    title: str
    title_source: TitleSource


@dataclasses.dataclass(frozen=True)
class DeleteConversationRequest:
    conversation_id: str


@dataclasses.dataclass(frozen=True)
class DeleteConversationResult:
    conversation_id: str
    deleted: bool


@dataclasses.dataclass(frozen=True)
class TitlePollingConfig:
    poll_interval: dt.timedelta = DEFAULT_TITLE_POLL_INTERVAL
    post_turn_window: dt.timedelta = DEFAULT_TITLE_POST_TURN_WINDOW


class ConversationStore(Protocol):
    async def list_conversations(self) -> tuple[ConversationSummary, ...]: ...

    async def get_conversation(
        self,
        conversation_id: str,
        *,
        include_history: bool = True,
    ) -> ConversationSummary | None: ...

    async def rename_conversation(
        self,
        conversation_id: str,
        title: str,
    ) -> ConversationSummary: ...

    async def delete_conversation(self, conversation_id: str) -> bool: ...


@dataclasses.dataclass(frozen=True)
class ConversationRead:
    conversation_id: str
    through_id: int
    advanced: bool


class ConversationReadStore(Protocol):
    def list_reads(self) -> dict[str, int]: ...

    def advance(self, conversation_id: str, through_id: int) -> ConversationRead: ...

    def delete(self, conversation_id: str) -> None: ...


class ConversationEmojiStore(Protocol):
    def list_emojis(self) -> dict[str, str]: ...

    def claim(self, conversation_id: str) -> bool: ...

    def save(self, conversation_id: str, emoji: str) -> bool: ...

    def delete(self, conversation_id: str) -> None: ...


@dataclasses.dataclass(frozen=True)
class ConversationEmojis:
    store: ConversationEmojiStore
    choose: Callable[[str], Awaitable[str | None]]


class ConversationEventPublisher(Protocol):
    async def publish_conversation(self, event: ConversationEvent) -> None: ...

    async def publish_conversation_read(self, event: ConversationRead) -> None: ...


@dataclasses.dataclass(frozen=True)
class ConversationDependencies:
    store: ConversationStore
    event_publisher: ConversationEventPublisher
    clock: Callable[[], dt.datetime]
    scheduler: chat_domain.DeltaFlushScheduler
    reads: ConversationReadStore
    emojis: ConversationEmojis | None = None
    is_turn_active: Callable[[str], bool] | None = None
    on_conversation_deleted: Callable[[str], None] | None = None


@dataclasses.dataclass
class _TitlePollerState:
    post_turn_deadline: dt.datetime | None = None
    timer: chat_domain.TimerHandle | None = None
    poll_immediately: bool = False


def is_final_title_source(source: TitleSource | None) -> bool:
    return source in (TitleSource.LLM, TitleSource.USER)


def validate_conversation_title(raw: str) -> str:
    if any(unicodedata.category(ch) == "Cc" and ch not in "\t\r\n" for ch in raw):
        msg = "title must not contain control characters"
        raise chat_domain.InvalidChatParamsError(msg)
    stripped = "".join(ch for ch in raw if ch not in _INVISIBLE_TITLE_CHARS)
    cleaned = _WHITESPACE_RUN_PATTERN.sub(" ", stripped).strip()
    if not cleaned:
        msg = "title must not be empty"
        raise chat_domain.InvalidChatParamsError(msg)
    if len(cleaned) > MAX_TITLE_LENGTH:
        msg = f"title must not exceed {MAX_TITLE_LENGTH} characters"
        raise chat_domain.InvalidChatParamsError(msg)
    return cleaned


class ConversationService:
    def __init__(
        self,
        deps: ConversationDependencies,
        *,
        polling_config: TitlePollingConfig | None = None,
    ) -> None:
        self._store = deps.store
        self._reads = deps.reads
        self._emojis = deps.emojis
        self._emoji_jobs: dict[str, chat_domain.TimerHandle] = {}
        self._mutations: weakref.WeakValueDictionary[str, asyncio.Lock] = (
            weakref.WeakValueDictionary()
        )
        self._event_publisher = deps.event_publisher
        self._clock = deps.clock
        self._scheduler = deps.scheduler
        self._is_turn_active = deps.is_turn_active
        self._on_conversation_deleted = deps.on_conversation_deleted
        self._polling_config = (
            polling_config if polling_config is not None else TitlePollingConfig()
        )
        self._known_titles: dict[str, tuple[str | None, TitleSource | None]] = {}
        self._settled_conversations: set[str] = set()
        self._pollers: dict[str, _TitlePollerState] = {}
        self._closed = False

    async def sync_conversations(self) -> tuple[ConversationSummary, ...]:
        summaries = await self._store.list_conversations()
        for summary in summaries:
            if summary.conversation_id in self._pollers:
                await self._handle_polled_summary(summary)
            else:
                self._record_known_summary(summary)
        reads = self._reads.list_reads()
        emojis = self._emojis.store.list_emojis() if self._emojis else {}
        if not reads and not emojis:
            return summaries
        return tuple(
            dataclasses.replace(
                summary,
                last_read_message_id=reads.get(
                    summary.conversation_id, summary.last_read_message_id
                ),
                emoji=emojis.get(summary.conversation_id),
            )
            if summary.conversation_id in reads or summary.conversation_id in emojis
            else summary
            for summary in summaries
        )

    def _mutation_lock(self, conversation_id: str) -> asyncio.Lock:
        return self._mutations.setdefault(conversation_id, asyncio.Lock())

    async def read_conversation(
        self, conversation_id: str, through_id: int
    ) -> ConversationRead:
        conversation_id = chat_domain.validate_conversation_id(conversation_id)
        async with self._mutation_lock(conversation_id):
            summary = await self._store.get_conversation(conversation_id)
            if summary is None:
                msg = f"conversation {conversation_id!r} not found"
                raise ConversationNotFoundError(msg)
            latest = summary.latest_message_id
            if latest is None or not 0 < through_id <= latest:
                msg = "through_id is outside the conversation history"
                raise chat_domain.InvalidChatParamsError(msg)
            result = self._reads.advance(conversation_id, through_id)
        await self._event_publisher.publish_conversation_read(result)
        return result

    async def rename_conversation(
        self,
        request: RenameConversationRequest,
    ) -> RenameConversationResult:
        conversation_id = chat_domain.validate_conversation_id(
            request.conversation_id,
        )
        title = validate_conversation_title(request.title)
        summary = await self._store.rename_conversation(conversation_id, title)
        resolved_title = summary.title if summary.title is not None else title
        self._cancel_poller(conversation_id)
        self._known_titles[conversation_id] = (resolved_title, TitleSource.USER)
        self._settled_conversations.add(conversation_id)
        await self._event_publisher.publish_conversation(
            ConversationEvent(
                conversation_id=conversation_id,
                action=ConversationEventAction.UPDATED,
                title=resolved_title,
                title_source=TitleSource.USER,
                latest_message_id=summary.latest_message_id,
                created_at_ms=summary.created_at_ms,
                updated_at_ms=summary.updated_at_ms,
                timestamp_ms=self._now_ms(),
            ),
        )
        return RenameConversationResult(
            conversation_id=conversation_id,
            title=resolved_title,
            title_source=TitleSource.USER,
        )

    async def delete_conversation(
        self,
        request: DeleteConversationRequest,
    ) -> DeleteConversationResult:
        conversation_id = chat_domain.validate_conversation_id(
            request.conversation_id,
        )
        async with self._mutation_lock(conversation_id):
            if self._is_turn_active is not None and self._is_turn_active(
                conversation_id
            ):
                msg = "cannot delete a conversation while Hermes is responding"
                raise ConversationConflictError(msg)

            self._cancel_poller(conversation_id)
            if not await self._store.delete_conversation(conversation_id):
                return DeleteConversationResult(conversation_id, deleted=False)
            self._reads.delete(conversation_id)
            if job := self._emoji_jobs.pop(conversation_id, None):
                job.cancel()
            if self._emojis:
                self._emojis.store.delete(conversation_id)

        self._known_titles.pop(conversation_id, None)
        self._settled_conversations.discard(conversation_id)
        if self._on_conversation_deleted is not None:
            self._on_conversation_deleted(conversation_id)
        await self._event_publisher.publish_conversation(
            ConversationEvent(
                conversation_id=conversation_id,
                action=ConversationEventAction.DELETED,
                timestamp_ms=self._now_ms(),
            ),
        )
        return DeleteConversationResult(
            conversation_id=conversation_id,
            deleted=True,
        )

    def on_turn_started(self, conversation_id: str) -> None:
        self._reset_polling(conversation_id, post_turn=False)

    def on_turn_completed(self, conversation_id: str) -> None:
        self._reset_polling(conversation_id, post_turn=True)

    def suggest_emoji(self, conversation_id: str, text: str) -> None:
        emojis = self._emojis
        if self._closed or not emojis or conversation_id in self._emoji_jobs:
            return
        topic = text.strip()
        if not topic or topic.startswith("/") or _GREETING.fullmatch(topic):
            return
        excerpt = topic[:_MAX_TOPIC_LENGTH]
        self._emoji_jobs[conversation_id] = self._scheduler.schedule_later(
            0, lambda: self._generate_emoji(emojis, conversation_id, excerpt)
        )

    async def _generate_emoji(
        self, emojis: ConversationEmojis, conversation_id: str, excerpt: str
    ) -> None:
        job = self._emoji_jobs[conversation_id]
        try:
            if not emojis.store.claim(conversation_id):
                return
            choice = await emojis.choose(excerpt)
            if choice is None or self._emoji_jobs.get(conversation_id) is not job:
                return
            if emojis.store.save(conversation_id, choice):
                await self._event_publisher.publish_conversation(
                    ConversationEvent(
                        conversation_id=conversation_id,
                        action=ConversationEventAction.UPDATED,
                        timestamp_ms=self._now_ms(),
                        emoji=choice,
                    )
                )
        finally:
            if self._emoji_jobs.get(conversation_id) is job:
                del self._emoji_jobs[conversation_id]

    def close(self) -> None:
        self._closed = True
        for job in self._emoji_jobs.values():
            job.cancel()
        self._emoji_jobs.clear()
        for conversation_id in list(self._pollers):
            self._cancel_poller(conversation_id)

    def _reset_polling(self, conversation_id: str, *, post_turn: bool) -> None:
        if self._closed or conversation_id in self._settled_conversations:
            return
        poller = self._pollers.get(conversation_id)
        queued_or_running = poller is not None and poller.timer is None
        if poller is None:
            poller = _TitlePollerState()
            self._pollers[conversation_id] = poller
        elif poller.timer is not None:
            poller.timer.cancel()
            poller.timer = None
        poller.post_turn_deadline = (
            self._clock() + self._polling_config.post_turn_window if post_turn else None
        )
        poller.poll_immediately = post_turn
        if not queued_or_running:
            self._schedule_next_poll_or_stop(conversation_id, poller)

    def _cancel_poller(self, conversation_id: str) -> None:
        poller = self._pollers.pop(conversation_id, None)
        if poller is not None and poller.timer is not None:
            poller.timer.cancel()

    async def _run_poll_tick(
        self,
        conversation_id: str,
        poller: _TitlePollerState,
    ) -> None:
        if self._pollers.get(conversation_id) is not poller:
            return
        poller.timer = None
        poller.poll_immediately = False
        try:
            summary = await self._store.get_conversation(
                conversation_id, include_history=False
            )
            if summary is not None and self._pollers.get(conversation_id) is poller:
                await self._handle_polled_summary(summary)
        finally:
            if self._pollers.get(conversation_id) is poller:
                self._schedule_next_poll_or_stop(conversation_id, poller)

    async def _handle_polled_summary(
        self,
        summary: ConversationSummary,
    ) -> None:
        conversation_id = summary.conversation_id
        current = (summary.title, summary.title_source)
        previous = self._known_titles.get(conversation_id)
        is_new = conversation_id not in self._known_titles
        self._record_known_summary(summary)

        if not is_new and previous == current:
            return
        if is_new and summary.title is None:
            return

        action = (
            ConversationEventAction.CREATED
            if is_new
            else ConversationEventAction.UPDATED
        )
        await self._event_publisher.publish_conversation(
            ConversationEvent(
                conversation_id=conversation_id,
                action=action,
                title=summary.title,
                title_source=summary.title_source,
                latest_message_id=summary.latest_message_id,
                created_at_ms=summary.created_at_ms,
                updated_at_ms=summary.updated_at_ms,
                timestamp_ms=self._now_ms(),
            ),
        )

    def _schedule_next_poll_or_stop(
        self,
        conversation_id: str,
        poller: _TitlePollerState,
    ) -> None:
        if poller.poll_immediately:
            self._scheduler.schedule_soon(
                lambda: self._run_poll_tick(conversation_id, poller),
            )
            return

        interval = self._polling_config.poll_interval
        if poller.post_turn_deadline is not None:
            remaining = poller.post_turn_deadline - self._clock()
            if remaining <= dt.timedelta(0):
                self._cancel_poller(conversation_id)
                return
            elapsed = self._polling_config.post_turn_window - remaining
            backoff = min(elapsed, MAX_TITLE_POST_TURN_INTERVAL)
            interval = min(max(interval, backoff), remaining)
        poller.timer = self._scheduler.schedule_later(
            interval.total_seconds(),
            lambda: self._run_poll_tick(conversation_id, poller),
        )

    def _record_known_summary(self, summary: ConversationSummary) -> None:
        self._known_titles[summary.conversation_id] = (
            summary.title,
            summary.title_source,
        )
        if is_final_title_source(summary.title_source):
            self._settled_conversations.add(summary.conversation_id)
            self._cancel_poller(summary.conversation_id)

    def _now_ms(self) -> int:
        return chat_domain.datetime_to_epoch_ms(self._clock())
