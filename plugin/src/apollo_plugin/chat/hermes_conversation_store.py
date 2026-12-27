from __future__ import annotations

import asyncio
import contextlib
import dataclasses
import importlib
import logging
from typing import TYPE_CHECKING

from apollo_plugin import config as plugin_config
from apollo_plugin.chat import (
    conversations,
    hermes_media,
    hermes_persistence,
    talk,
)
from apollo_plugin.chat import domain as chat_domain

if TYPE_CHECKING:
    import pathlib
    from collections.abc import Callable, Mapping, Sequence

    from apollo_plugin.chat import history, message_store

_LOGGER = logging.getLogger(__name__)
_FINAL_TITLE_SOURCES = frozenset({"llm", "user"})
_CONFLICT_ERROR_NAMES = frozenset({"TitleConflict", "CanonicalTitleLocked"})


class HermesConversationStore:
    def __init__(
        self,
        hermes_home: pathlib.Path,
        *,
        persistence: hermes_persistence.Persistence,
        messages: message_store.SqlAlchemyMessageStore,
        route_cleaner: Callable[[Sequence[str]], None],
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
    ) -> conversations.ConversationSummary | None:
        summaries = await asyncio.to_thread(self._summaries, conversation_id)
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
        self, conversation_id: str | None = None
    ) -> tuple[conversations.ConversationSummary, ...]:
        latest = self._messages.latest(conversation_id)
        if not latest:
            return ()
        sessions: dict[str, hermes_persistence.SessionRecord] = {}
        are_titles_known = True
        try:
            with self._persistence.reader(self._hermes_home) as store:
                sessions = _matching_sessions(store, latest)
        except FileNotFoundError:
            pass
        except OSError as exc:
            _LOGGER.warning("failed to read Hermes session metadata: %s", exc)
            are_titles_known = False

        summaries = [
            _summary(key, message, sessions.get(key)) for key, message in latest.items()
        ]
        if are_titles_known:
            summaries = [self._titled(summary) for summary in summaries]
        summaries.sort(key=lambda item: item.updated_at_ms, reverse=True)
        return tuple(summaries)

    def _titled(
        self, summary: conversations.ConversationSummary
    ) -> conversations.ConversationSummary:
        """Name a Live call that Hermes hasn't seen after its first words."""
        if summary.title is not None:
            return summary
        first = self._messages.first(summary.conversation_id)
        if first is None or first.content.strip():
            return summary
        title = conversations.message_preview(
            talk.opening(first.spoken_lines), conversations.MAX_TITLE_LENGTH
        )
        return dataclasses.replace(summary, title=title or None)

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
            with self._persistence.writer(self._hermes_home) as store:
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
            removed_ids, busy_ids = self._delete_sessions(conversation_id)
        except OSError as exc:
            msg = f"failed to delete conversation {conversation_id!r}: {exc}"
            raise chat_domain.GatewayUnavailableError(msg) from exc

        if removed_ids:
            self._route_cleaner(removed_ids)
        if busy_ids:
            msg = "cannot delete a conversation while Hermes is working on it"
            raise conversations.ConversationConflictError(msg)
        self._messages.delete(conversation_id)
        return True

    def _delete_sessions(
        self, conversation_id: str
    ) -> tuple[tuple[str, ...], tuple[str, ...]]:
        with contextlib.ExitStack() as stack:
            try:
                store = stack.enter_context(self._persistence.writer(self._hermes_home))
            except FileNotFoundError:
                return (), ()
            sessions = hermes_persistence.collect_conversation_sessions(
                self._persistence, store, conversation_id
            )
            if not sessions:
                return (), ()
            outcome = store.sessions.delete_many(
                [session.session_id for session in sessions],
                skip_guarded=True,
                include_compression_chain=True,
                media_root=str(self._persistence.media_root()),
            )
            if outcome.removed_ids:
                importlib.import_module("session_retention").after_sessions_removed(
                    store,
                    store.scope.profile_dir,
                    outcome.removed_ids,
                    reason="delete",
                    primary=sessions[-1].session_id,
                    sessions_dir=self._hermes_home / "sessions",
                )
            if _only_lost_turns(store, outcome.skipped_guarded):
                _LOGGER.warning(
                    "Hermes kept sessions %s of a deleted chat because a turn was lost",
                    outcome.skipped_guarded,
                )
                return outcome.removed_ids, ()
            return outcome.removed_ids, outcome.skipped_guarded


def _only_lost_turns(
    store: hermes_persistence.PersistenceHandle, session_ids: Sequence[str]
) -> bool:
    """Hermes runs nothing in a session until its lost turn is resolved."""
    unfinished = [
        turns
        for session_id in session_ids
        if (turns := store.admissions.list(session_id=session_id))
    ]
    return bool(unfinished) and all(
        any(turn.status == "unknown" for turn in turns) for turns in unfinished
    )


def _matching_sessions(
    store: hermes_persistence.PersistenceHandle,
    latest: Mapping[str, history.HistoryMessage],
) -> dict[str, hermes_persistence.SessionRecord]:
    entries = store.sessions.list_gateway_sessions(
        platform=plugin_config.PLUGIN_NAME,
        active_only=False,
    )
    sessions: dict[str, hermes_persistence.SessionRecord] = {}
    for entry in entries:
        session = entry.session
        conversation_id = session.chat_id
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
) -> conversations.ConversationSummary:
    title = None
    is_title_final = False
    if session is not None:
        title = session.title or None
        source = session.title_source
        is_title_final = source is not None and source.value in _FINAL_TITLE_SOURCES
    return conversations.ConversationSummary(
        conversation_id=conversation_id,
        title=title,
        is_title_final=is_title_final,
        latest_message_id=message.message_id,
        latest_message_preview=_preview(message),
        updated_at_ms=message.timestamp_ms,
    )


def _preview(message: history.HistoryMessage) -> str:
    answer = conversations.message_preview(talk.newest_answer(message.spoken_lines))
    if answer:
        return answer
    if hermes_media.is_voice_message(message.attachments, message.content):
        return "Voice message"
    if message.attachments and not message.content.strip():
        return conversations.message_preview(message.attachments[0].name)
    return (
        conversations.message_preview(message.content)
        or conversations.message_preview(
            message.spoken_lines[-1].text if message.spoken_lines else ""
        )
        or "Stopped"
    )


def _set_session_title(
    store: hermes_persistence.PersistenceHandle,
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
