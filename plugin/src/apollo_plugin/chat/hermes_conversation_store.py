from __future__ import annotations

import asyncio
import importlib
import logging
from typing import TYPE_CHECKING, Any

from apollo_plugin import config as plugin_config
from apollo_plugin.chat import (
    conversations,
    hermes_history_store,
    hermes_persistence,
)
from apollo_plugin.chat import domain as chat_domain

if TYPE_CHECKING:
    import pathlib
    from collections.abc import Callable, Sequence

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
        history_store: hermes_history_store.HermesHistoryStore,
        *,
        reader_opener: hermes_persistence.PersistenceOpener | None = None,
        writer_opener: hermes_persistence.PersistenceOpener | None = None,
        route_cleaner: Callable[[Sequence[str]], None] | None = None,
        media_root_resolver: Callable[[], pathlib.Path] | None = None,
    ) -> None:
        self._hermes_home = history_store.hermes_home
        self._reader_opener = reader_opener
        self._writer_opener = writer_opener
        self._route_cleaner = route_cleaner
        self._media_root_resolver = media_root_resolver
        self._history = history_store

    async def list_conversations(self) -> tuple[conversations.ConversationSummary, ...]:
        return await asyncio.to_thread(self._list_conversations_sync)

    async def get_conversation(
        self,
        conversation_id: str,
        *,
        include_history: bool = True,
    ) -> conversations.ConversationSummary | None:
        return await asyncio.to_thread(
            self._get_conversation_sync,
            conversation_id,
            include_history=include_history,
        )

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

    def _list_conversations_sync(self) -> tuple[conversations.ConversationSummary, ...]:
        opener = hermes_persistence.resolve_persistence_reader_opener(
            self._reader_opener,
        )
        if opener is None or not self._can_read_store():
            return ()
        try:
            with opener(self._hermes_home) as store:
                return _read_conversation_summaries(store, self._history)
        except FileNotFoundError:
            return ()
        except OSError as exc:
            msg = f"failed to list Hermes conversations: {exc}"
            raise chat_domain.GatewayUnavailableError(msg) from exc

    def _get_conversation_sync(
        self,
        conversation_id: str,
        *,
        include_history: bool,
    ) -> conversations.ConversationSummary | None:
        opener = hermes_persistence.resolve_persistence_reader_opener(
            self._reader_opener,
        )
        if opener is None or not self._can_read_store():
            return None
        try:
            with opener(self._hermes_home) as store:
                entry = _find_conversation_entry(store, conversation_id)
                if entry is None:
                    return None
                return _map_entry_to_summary(
                    store, entry, include_history=include_history
                )
        except FileNotFoundError:
            return None
        except OSError as exc:
            _LOGGER.warning(
                "failed to read Hermes conversation %s: %s",
                conversation_id,
                exc,
            )
            return None

    def _rename_conversation_sync(
        self,
        conversation_id: str,
        title: str,
    ) -> conversations.ConversationSummary:
        opener = hermes_persistence.resolve_persistence_writer_opener(
            self._writer_opener,
        )
        if opener is None:
            msg = "Hermes persistence store is unavailable"
            raise chat_domain.GatewayUnavailableError(msg)
        if self._writer_opener is None and not hermes_persistence.state_db_exists(
            self._hermes_home,
        ):
            msg = f"conversation {conversation_id!r} not found"
            raise conversations.ConversationNotFoundError(msg)

        try:
            with opener(self._hermes_home) as store:
                return _rename_in_store(store, conversation_id, title)
        except (
            conversations.ConversationNotFoundError,
            conversations.ConversationConflictError,
            chat_domain.InvalidChatParamsError,
        ):
            raise
        except OSError as exc:
            msg = f"failed to rename conversation {conversation_id!r}: {exc}"
            raise chat_domain.GatewayUnavailableError(msg) from exc

    def _delete_conversation_sync(self, conversation_id: str) -> bool:
        opener = hermes_persistence.resolve_persistence_writer_opener(
            self._writer_opener,
        )
        if opener is None:
            msg = "Hermes persistence store is unavailable"
            raise chat_domain.GatewayUnavailableError(msg)
        if self._writer_opener is None and not hermes_persistence.state_db_exists(
            self._hermes_home,
        ):
            return False

        media_root = str(self._resolve_media_root())
        try:
            with opener(self._hermes_home) as store:
                removed_ids = _delete_in_store(
                    store,
                    self._hermes_home,
                    conversation_id,
                    media_root=media_root,
                )
        except conversations.ConversationConflictError:
            raise
        except OSError as exc:
            msg = f"failed to delete conversation {conversation_id!r}: {exc}"
            raise chat_domain.GatewayUnavailableError(msg) from exc

        if not removed_ids:
            return False
        if self._route_cleaner is not None:
            self._route_cleaner(removed_ids)
        return True

    def _can_read_store(self) -> bool:
        return self._reader_opener is not None or hermes_persistence.state_db_exists(
            self._hermes_home,
        )

    def _resolve_media_root(self) -> pathlib.Path:
        if self._media_root_resolver is not None:
            return self._media_root_resolver()
        fallback = self._hermes_home / "cache" / "documents" / "native-inputs"
        try:
            module = importlib.import_module("gateway.session_ingress_media")
        except ImportError:
            return fallback
        fn = getattr(module, "native_inputs_root", None)
        if not callable(fn):
            return fallback
        result = fn()
        return result if isinstance(result, type(self._hermes_home)) else fallback


def _rename_in_store(
    store: hermes_persistence.PersistenceHandle,
    conversation_id: str,
    title: str,
) -> conversations.ConversationSummary:
    entry = _find_conversation_entry(store, conversation_id)
    if entry is None:
        msg = f"conversation {conversation_id!r} not found"
        raise conversations.ConversationNotFoundError(msg)
    session = getattr(entry, "session", entry)
    session_id = getattr(session, "session_id", None)
    if not isinstance(session_id, str) or not session_id:
        msg = f"conversation {conversation_id!r} not found"
        raise conversations.ConversationNotFoundError(msg)
    _set_session_title(store, session_id, title)
    refreshed = _find_conversation_entry(store, conversation_id)
    summary = _map_entry_to_summary(store, refreshed) if refreshed is not None else None
    if summary is None:
        msg = f"conversation {conversation_id!r} not found"
        raise conversations.ConversationNotFoundError(msg)
    return summary


def _delete_in_store(
    store: hermes_persistence.PersistenceHandle,
    hermes_home: pathlib.Path,
    conversation_id: str,
    *,
    media_root: str,
) -> tuple[str, ...]:
    session_ids = _collect_conversation_session_ids(store, conversation_id)
    if not session_ids:
        return ()
    removed_ordered: dict[str, None] = {}
    for session_id in session_ids:
        if session_id in removed_ordered:
            continue
        removed_ordered.update(
            dict.fromkeys(
                _delete_single_session(
                    store,
                    session_id,
                    media_root=media_root,
                ),
            ),
        )
    removed_ids = tuple(removed_ordered)
    if removed_ids:
        _run_after_sessions_removed(
            store,
            hermes_home,
            removed_ids,
            primary_session_id=session_ids[-1],
        )
    return removed_ids


def _read_conversation_summaries(
    store: hermes_persistence.PersistenceHandle,
    history_store: hermes_history_store.HermesHistoryStore,
) -> tuple[conversations.ConversationSummary, ...]:
    entries = store.sessions.list_gateway_sessions(
        platform=plugin_config.PLUGIN_NAME,
        active_only=False,
    )
    summaries: list[conversations.ConversationSummary] = []
    seen_ids: set[str] = set()
    for entry in entries:
        summary = _map_entry_to_summary(
            store, entry, gateway_entries=entries, history_store=history_store
        )
        if summary is None or summary.conversation_id in seen_ids:
            continue
        seen_ids.add(summary.conversation_id)
        summaries.append(summary)
    summaries.sort(key=lambda item: item.updated_at_ms, reverse=True)
    return tuple(summaries)


def _find_conversation_entry(
    store: hermes_persistence.PersistenceHandle,
    conversation_id: str,
) -> object | None:
    entries = store.sessions.list_gateway_sessions(
        platform=plugin_config.PLUGIN_NAME,
        active_only=False,
    )
    for entry in entries:
        session = getattr(entry, "session", entry)
        if hermes_persistence.is_excluded_session(session):
            continue
        if hermes_persistence.extract_session_conversation_id(session) == (
            conversation_id
        ):
            return entry
    return None


def _collect_conversation_session_ids(
    store: hermes_persistence.PersistenceHandle,
    conversation_id: str,
) -> tuple[str, ...]:
    sessions = hermes_persistence.collect_conversation_sessions(
        store,
        conversation_id,
        include_excluded_matches=True,
    )
    return tuple(
        session_id
        for session in sessions
        if isinstance(session_id := getattr(session, "session_id", None), str)
        and session_id
    )


def _map_entry_to_summary(
    store: hermes_persistence.PersistenceHandle,
    entry: object,
    *,
    gateway_entries: Sequence[object] | None = None,
    history_store: hermes_history_store.HermesHistoryStore | None = None,
    include_history: bool = True,
) -> conversations.ConversationSummary | None:
    session = getattr(entry, "session", entry)
    if hermes_persistence.is_excluded_session(session):
        return None
    raw_conversation_id = hermes_persistence.extract_session_conversation_id(session)
    if raw_conversation_id is None:
        return None
    try:
        conversation_id = chat_domain.validate_conversation_id(raw_conversation_id)
    except chat_domain.InvalidChatParamsError:
        return None

    created_at_ms = hermes_persistence.epoch_seconds_to_ms(
        getattr(session, "started_at", None),
    )
    if created_at_ms is None:
        created_at_ms = 0
    updated_at_ms = (
        hermes_persistence.epoch_seconds_to_ms(getattr(entry, "last_active", None))
        or hermes_persistence.epoch_seconds_to_ms(
            getattr(session, "last_activity_at", None),
        )
        or created_at_ms
    )

    raw_title = getattr(session, "title", None)
    title = raw_title if isinstance(raw_title, str) and raw_title else None
    title_source = _map_title_source(getattr(session, "title_source", None))
    latest_message_id = None
    preview = None
    if include_history:
        latest_message_id, preview = _read_latest_message(
            store, conversation_id, session, gateway_entries, history_store
        )

    return conversations.ConversationSummary(
        conversation_id=conversation_id,
        title=title,
        title_source=title_source,
        latest_message_id=latest_message_id,
        latest_message_preview=preview,
        created_at_ms=created_at_ms,
        updated_at_ms=updated_at_ms,
    )


def _read_latest_message(
    store: hermes_persistence.PersistenceHandle,
    conversation_id: str,
    session: object,
    gateway_entries: Sequence[object] | None,
    history_store: hermes_history_store.HermesHistoryStore | None,
) -> tuple[int | None, str | None]:
    has_rows, messages = hermes_history_store.read_visible_history_in_store(
        store, conversation_id, gateway_entries=gateway_entries
    )
    if messages is not None and messages:
        preview = (
            history_store.latest_preview(conversation_id, messages)
            if history_store is not None
            else None
        )
        return messages[-1].message_id, preview
    session_id = getattr(session, "session_id", None)
    if not has_rows and isinstance(session_id, str) and session_id:
        return _read_latest_message_id(store, session_id), None
    return None, None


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


def _read_latest_message_id(
    store: hermes_persistence.PersistenceHandle,
    session_id: str,
) -> int | None:
    revision_fn = getattr(store.messages, "conversation_revision", None)
    if callable(revision_fn):
        revision = revision_fn(session_id, include_lineage=True)
        max_id = getattr(revision, "max_active_id", None)
        if isinstance(max_id, int) and not isinstance(max_id, bool) and max_id > 0:
            return max_id

    watermark_fn = getattr(store.messages, "active_watermark", None)
    if callable(watermark_fn):
        watermark = watermark_fn(session_id)
        last_active = getattr(watermark, "last_active", None)
        if (
            isinstance(last_active, int)
            and not isinstance(last_active, bool)
            and last_active > 0
        ):
            return last_active

    return None


def _set_session_title(
    store: hermes_persistence.PersistenceHandle,
    session_id: str,
    title: str,
) -> None:
    set_title_fn = getattr(store.sessions, "set_title", None)
    if not callable(set_title_fn):
        msg = "Hermes session store does not support renaming conversations"
        raise chat_domain.GatewayUnavailableError(msg)
    try:
        set_title_fn(session_id, title)
    except Exception as exc:
        if type(exc).__name__ in _CONFLICT_ERROR_NAMES:
            raise conversations.ConversationConflictError(str(exc)) from exc
        if isinstance(exc, ValueError):
            raise chat_domain.InvalidChatParamsError(str(exc)) from exc
        raise


def _delete_single_session(
    store: hermes_persistence.PersistenceHandle,
    session_id: str,
    *,
    media_root: str,
) -> tuple[str, ...]:
    delete_fn = getattr(store.sessions, "delete", None)
    if not callable(delete_fn):
        msg = "Hermes session store does not support deleting conversations"
        raise chat_domain.GatewayUnavailableError(msg)
    try:
        raw_removed: Any = delete_fn(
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
    store: hermes_persistence.PersistenceHandle,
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
    scope = getattr(store, "scope", None)
    profile_dir = getattr(scope, "profile_dir", hermes_home)
    hook(
        store,
        profile_dir,
        tuple(removed_ids),
        reason="delete",
        primary=primary_session_id,
        sessions_dir=hermes_home / "sessions",
    )
