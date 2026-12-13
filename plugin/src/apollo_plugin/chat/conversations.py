from __future__ import annotations

import dataclasses
import datetime as dt
import enum
import re
import unicodedata
from typing import TYPE_CHECKING, Protocol

from apollo_plugin.chat import domain as chat_domain

if TYPE_CHECKING:
    from collections.abc import Callable

MAX_TITLE_LENGTH = 100
MAX_PREVIEW_LENGTH = 160
DEFAULT_TITLE_POLL_INTERVAL = dt.timedelta(seconds=1)
DEFAULT_TITLE_POST_TURN_WINDOW = dt.timedelta(seconds=10)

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
    ) -> ConversationSummary | None: ...

    async def rename_conversation(
        self,
        conversation_id: str,
        title: str,
    ) -> ConversationSummary: ...

    async def delete_conversation(self, conversation_id: str) -> bool: ...


class ConversationEventPublisher(Protocol):
    async def publish_conversation(self, event: ConversationEvent) -> None: ...


@dataclasses.dataclass(frozen=True)
class ConversationDependencies:
    store: ConversationStore
    event_publisher: ConversationEventPublisher
    clock: Callable[[], dt.datetime]
    scheduler: chat_domain.DeltaFlushScheduler
    is_turn_active: Callable[[str], bool] | None = None
    on_conversation_deleted: Callable[[str], None] | None = None


@dataclasses.dataclass
class _TitlePollerState:
    generation: int
    turn_active: bool = False
    post_turn_deadline: dt.datetime | None = None
    timer: chat_domain.TimerHandle | None = None
    poll_in_progress: bool = False
    reschedule_requested: bool = False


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
        self._generation = 0
        self._closed = False

    async def sync_conversations(self) -> tuple[ConversationSummary, ...]:
        summaries = await self._store.list_conversations()
        for summary in summaries:
            self._record_known_summary(summary)
        return summaries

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
        if self._is_turn_active is not None and self._is_turn_active(conversation_id):
            msg = "cannot delete a conversation while Hermes is responding"
            raise ConversationConflictError(msg)

        self._cancel_poller(conversation_id)
        deleted = await self._store.delete_conversation(conversation_id)
        if not deleted:
            return DeleteConversationResult(
                conversation_id=conversation_id,
                deleted=False,
            )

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
        if self._closed or conversation_id in self._settled_conversations:
            return
        poller = self._pollers.get(conversation_id)
        if poller is None:
            poller = self._create_poller(conversation_id, turn_active=True)
            self._arm_poll_timer(
                conversation_id,
                poller,
                self._polling_config.poll_interval.total_seconds(),
            )
            return
        poller.turn_active = True
        poller.post_turn_deadline = None
        if poller.timer is None and not poller.poll_in_progress:
            self._arm_poll_timer(
                conversation_id,
                poller,
                self._polling_config.poll_interval.total_seconds(),
            )

    def on_turn_completed(self, conversation_id: str) -> None:
        if self._closed or conversation_id in self._settled_conversations:
            return
        deadline = self._clock() + self._polling_config.post_turn_window
        poller = self._pollers.get(conversation_id)
        if poller is None:
            poller = self._create_poller(
                conversation_id,
                turn_active=False,
                post_turn_deadline=deadline,
            )
            self._schedule_immediate_poll(conversation_id, poller)
            return
        poller.turn_active = False
        poller.post_turn_deadline = deadline
        self._cancel_timer(poller)
        if poller.poll_in_progress:
            poller.reschedule_requested = True
            return
        self._schedule_immediate_poll(conversation_id, poller)

    def close(self) -> None:
        self._closed = True
        for conversation_id in list(self._pollers):
            self._cancel_poller(conversation_id)

    def _create_poller(
        self,
        conversation_id: str,
        *,
        turn_active: bool,
        post_turn_deadline: dt.datetime | None = None,
    ) -> _TitlePollerState:
        self._generation += 1
        poller = _TitlePollerState(
            generation=self._generation,
            turn_active=turn_active,
            post_turn_deadline=post_turn_deadline,
        )
        self._pollers[conversation_id] = poller
        return poller

    def _cancel_poller(self, conversation_id: str) -> None:
        poller = self._pollers.pop(conversation_id, None)
        if poller is not None:
            self._cancel_timer(poller)

    def _cancel_timer(self, poller: _TitlePollerState) -> None:
        if poller.timer is not None:
            poller.timer.cancel()
            poller.timer = None

    def _schedule_immediate_poll(
        self,
        conversation_id: str,
        poller: _TitlePollerState,
    ) -> None:
        self._scheduler.schedule_soon(
            lambda: self._run_poll_tick(conversation_id, poller),
        )

    def _arm_poll_timer(
        self,
        conversation_id: str,
        poller: _TitlePollerState,
        delay_seconds: float,
    ) -> None:
        poller.timer = self._scheduler.schedule_later(
            delay_seconds,
            lambda: self._run_poll_tick(conversation_id, poller),
        )

    def _is_current_poller(
        self,
        conversation_id: str,
        poller: _TitlePollerState,
    ) -> bool:
        return (
            not self._closed
            and self._pollers.get(conversation_id) is poller
            and conversation_id not in self._settled_conversations
        )

    async def _run_poll_tick(
        self,
        conversation_id: str,
        poller: _TitlePollerState,
    ) -> None:
        if not self._is_current_poller(conversation_id, poller):
            return
        if poller.poll_in_progress:
            return
        poller.timer = None
        poller.poll_in_progress = True
        poller.reschedule_requested = False
        try:
            should_continue = await self._poll_once(conversation_id, poller)
        finally:
            poller.poll_in_progress = False

        if should_continue and self._is_current_poller(conversation_id, poller):
            self._schedule_next_poll_or_stop(conversation_id, poller)

    async def _poll_once(
        self,
        conversation_id: str,
        poller: _TitlePollerState,
    ) -> bool:
        summary = await self._store.get_conversation(conversation_id)
        if not self._is_current_poller(conversation_id, poller):
            return False
        if summary is None:
            return True
        await self._handle_polled_summary(summary)
        if not self._is_current_poller(conversation_id, poller):
            return False
        if is_final_title_source(summary.title_source):
            self._cancel_poller(conversation_id)
            return False
        return True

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
        if poller.reschedule_requested:
            poller.reschedule_requested = False
            self._schedule_immediate_poll(conversation_id, poller)
            return

        interval_seconds = self._polling_config.poll_interval.total_seconds()
        if poller.turn_active:
            self._arm_poll_timer(conversation_id, poller, interval_seconds)
            return

        deadline = poller.post_turn_deadline
        if deadline is None:
            self._cancel_poller(conversation_id)
            return
        remaining_seconds = (deadline - self._clock()).total_seconds()
        if remaining_seconds <= 0:
            self._cancel_poller(conversation_id)
            return
        self._arm_poll_timer(
            conversation_id,
            poller,
            min(interval_seconds, remaining_seconds),
        )

    def _record_known_summary(self, summary: ConversationSummary) -> None:
        self._known_titles[summary.conversation_id] = (
            summary.title,
            summary.title_source,
        )
        if is_final_title_source(summary.title_source):
            self._settled_conversations.add(summary.conversation_id)

    def _now_ms(self) -> int:
        return chat_domain.datetime_to_epoch_ms(self._clock())
