from __future__ import annotations

import asyncio
import contextlib
import importlib
import logging
from typing import TYPE_CHECKING

from apollo_plugin import config as plugin_config
from apollo_plugin.chat import conversations, hermes_media, hermes_persistence
from apollo_plugin.chat import domain as chat_domain

if TYPE_CHECKING:
    import pathlib
    from collections.abc import Callable, Mapping, Sequence

    from apollo_plugin.chat import history, message_store

_LOGGER = logging.getLogger(__name__)
_CONFLICT_ERROR_NAMES = frozenset(
    {
        "TitleConflict",
        "CanonicalTitleLocked",
        "SessionWriteGuarded",
        "CompressionInProgress",
        "CompressionBusy",
    },
)


class HermesConversationStore:
    def __init__(
        self,
        hermes_home: pathlib.Path,
        *,
        persistence: hermes_persistence.Persistence,
        messages: message_store.SqlAlchemyMessageStore,
        route_cleaner: Callable[[Sequence[str]], None] | None = None,
    ) -> None:
        self._hermes_home = hermes_home
        self._persistence = persistence
        self._messages = messages
        self._route_cleaner = route_cleaner

    async def list_conversations(self) -> tuple[conversations.ConversationSummary, ...]:
        return await asyncio.to_thread(self._summaries)

    async def get_conversation(
        self,
        conversation_id: str,
        *,
        include_history: bool = True,
    ) -> conversations.ConversationSummary | None:
        summaries = await asyncio.to_thread(
            self._summaries, conversation_id, include_history=include_history
        )
        return summaries[0] if summaries else None

    async def rename_conversation(
        self,
        conversation_id: str,
        title: str,
    ) -> conversations.ConversationSummary:
        return await asyncio.to_thread(
            self._rename_conversation_sync,
            conversation_id,
            title,
        )

    async def delete_conversation(self, conversation_id: str) -> bool:
        return await asyncio.to_thread(
            self._delete_conversation_sync,
            conversation_id,
        )

    def _summaries(
        self, conversation_id: str | None = None, *, include_history: bool = True
    ) -> tuple[conversations.ConversationSummary, ...]:
        latest = self._messages.latest(conversation_id)
        if not latest:
            return ()
        sessions: dict[str, hermes_persistence.SessionRecord] = {}
        try:
            with self._persistence.open_reader(self._hermes_home) as store:
                sessions = _matching_sessions(store, latest)
        except FileNotFoundError:
            pass
        except OSError as exc:
            _LOGGER.warning("failed to read Hermes session metadata: %s", exc)

        summaries = [
            _summary(key, message, sessions.get(key), include_history=include_history)
            for key, message in latest.items()
        ]
        summaries.sort(key=lambda item: item.updated_at_ms, reverse=True)
        return tuple(summaries)

    def _rename_conversation_sync(
        self,
        conversation_id: str,
        title: str,
    ) -> conversations.ConversationSummary:
        latest = self._messages.latest(conversation_id)
        missing = f"conversation {conversation_id!r} not found"
        if not latest:
            raise conversations.ConversationNotFoundError(missing)
        try:
            with self._persistence.open_writer(self._hermes_home) as store:
                session = _matching_sessions(store, latest).get(conversation_id)
                if session is None:
                    raise conversations.ConversationNotFoundError(missing)
                _set_session_title(store, session.session_id, title)
                refreshed = store.sessions.get(session.session_id)
                if refreshed is None:
                    raise conversations.ConversationNotFoundError(missing)
                return _summary(conversation_id, latest[conversation_id], refreshed)
        except FileNotFoundError as exc:
            raise conversations.ConversationNotFoundError(missing) from exc
        except OSError as exc:
            msg = f"failed to rename conversation {conversation_id!r}: {exc}"
            raise chat_domain.GatewayUnavailableError(msg) from exc

    def _delete_conversation_sync(self, conversation_id: str) -> bool:
        if not self._messages.latest(conversation_id):
            return False
        try:
            removed_ids = self._delete_sessions(conversation_id)
        except OSError as exc:
            msg = f"failed to delete conversation {conversation_id!r}: {exc}"
            raise chat_domain.GatewayUnavailableError(msg) from exc

        if removed_ids and self._route_cleaner is not None:
            self._route_cleaner(removed_ids)
        self._messages.delete(conversation_id)
        return True

    def _delete_sessions(self, conversation_id: str) -> tuple[str, ...]:
        with contextlib.ExitStack() as stack:
            try:
                store = stack.enter_context(
                    self._persistence.open_writer(self._hermes_home)
                )
            except FileNotFoundError:
                return ()
            sessions = hermes_persistence.collect_conversation_sessions(
                store, conversation_id
            )
            if not sessions:
                return ()
            removed_ids = _delete_in_store(
                store, sessions, media_root=str(self._persistence.media_root())
            )
            if removed_ids:
                _run_after_sessions_removed(
                    store,
                    self._hermes_home,
                    removed_ids,
                    primary_session_id=sessions[-1].session_id,
                )
            return removed_ids


def _delete_in_store(
    store: hermes_persistence.Store,
    sessions: Sequence[hermes_persistence.SessionRecord],
    *,
    media_root: str,
) -> tuple[str, ...]:
    removed_ordered: dict[str, None] = {}
    for session in sessions:
        if session.session_id in removed_ordered:
            continue
        removed = _delete_single_session(
            store, session.session_id, media_root=media_root
        )
        for session_id in removed:
            removed_ordered[session_id] = None
    return tuple(removed_ordered)


def _matching_sessions(
    store: hermes_persistence.Store,
    latest: Mapping[str, history.HistoryMessage],
) -> dict[str, hermes_persistence.SessionRecord]:
    entries = store.sessions.list_gateway_sessions(
        platform=plugin_config.PLUGIN_NAME,
        active_only=False,
    )
    sessions: dict[str, hermes_persistence.SessionRecord] = {}
    for entry in entries:
        session = entry.session
        conversation_id = hermes_persistence.extract_session_conversation_id(session)
        if conversation_id is None or conversation_id not in latest:
            continue
        if hermes_persistence.is_excluded_session(session):
            continue
        sessions.setdefault(conversation_id, session)
        if len(sessions) == len(latest):
            break
    return sessions


def _summary(
    conversation_id: str,
    message: history.HistoryMessage,
    session: hermes_persistence.SessionRecord | None,
    *,
    include_history: bool = True,
) -> conversations.ConversationSummary:
    raw_title = getattr(session, "title", None)
    created_at_ms = message.timestamp_ms
    if session is not None:
        created_at_ms = min(created_at_ms, round(session.started_at * 1000))
    return conversations.ConversationSummary(
        conversation_id=conversation_id,
        title=raw_title if isinstance(raw_title, str) and raw_title else None,
        title_source=_map_title_source(getattr(session, "title_source", None)),
        latest_message_id=message.message_id if include_history else None,
        latest_message_preview=_preview(message) if include_history else None,
        created_at_ms=created_at_ms,
        updated_at_ms=message.timestamp_ms,
    )


def _preview(message: history.HistoryMessage) -> str:
    if hermes_media.is_voice_message(message.attachments, message.content):
        return "Voice message"
    if message.attachments and not message.content.strip():
        return conversations.message_preview(message.attachments[0].name)
    return conversations.message_preview(message.content)


def _map_title_source(raw: object) -> conversations.TitleSource | None:
    if raw is None:
        return None
    raw_value = getattr(raw, "value", raw)
    if not isinstance(raw_value, str):
        return None
    normalized = raw_value.strip().lower()
    for candidate in conversations.TitleSource:
        if candidate.value == normalized:
            return candidate
    return None


def _set_session_title(
    store: hermes_persistence.Store,
    session_id: str,
    title: str,
) -> None:
    try:
        store.sessions.set_title(session_id, title)
    except Exception as exc:
        if type(exc).__name__ in _CONFLICT_ERROR_NAMES:
            raise conversations.ConversationConflictError(str(exc)) from exc
        if isinstance(exc, ValueError):
            raise chat_domain.InvalidChatParamsError(str(exc)) from exc
        raise


def _delete_single_session(
    store: hermes_persistence.Store,
    session_id: str,
    *,
    media_root: str,
) -> tuple[str, ...]:
    try:
        raw_removed = store.sessions.delete(
            session_id,
            refuse_guarded=True,
            include_compression_chain=True,
            media_root=media_root,
        )
    except Exception as exc:
        if type(exc).__name__ in _CONFLICT_ERROR_NAMES:
            raise conversations.ConversationConflictError(str(exc)) from exc
        raise
    if isinstance(raw_removed, (list, tuple)):
        return tuple(str(item) for item in raw_removed)
    return (session_id,) if raw_removed else ()


def _run_after_sessions_removed(
    store: hermes_persistence.Store,
    hermes_home: pathlib.Path,
    removed_ids: Sequence[str],
    *,
    primary_session_id: str,
) -> None:
    try:
        module = importlib.import_module("session_retention")
    except ImportError:
        return
    hook = getattr(module, "after_sessions_removed", None)
    if not callable(hook):
        return
    scope = getattr(store.handle, "scope", None)
    profile_dir = getattr(scope, "profile_dir", hermes_home)
    hook(
        store.handle,
        profile_dir,
        tuple(removed_ids),
        reason="delete",
        primary=primary_session_id,
        sessions_dir=hermes_home / "sessions",
    )
