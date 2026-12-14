from __future__ import annotations

import asyncio
import logging
from typing import TYPE_CHECKING

from apollo_plugin import config as plugin_config
from apollo_plugin.chat import domain as chat_domain
from apollo_plugin.chat import hermes_history_store, hermes_persistence, history

if TYPE_CHECKING:
    import pathlib
    from collections.abc import Callable

    from apollo_plugin.inbox import domain as inbox_domain

_LOGGER = logging.getLogger(__name__)


class HermesTranscriptReader:
    def __init__(
        self,
        hermes_home: pathlib.Path,
        *,
        persistence: hermes_persistence.Persistence,
        lookup_card: Callable[[str], inbox_domain.InboxCard | None] | None = None,
    ) -> None:
        self._hermes_home = hermes_home
        self._persistence = persistence
        self._lookup_card = lookup_card

    async def latest_message_id(self, conversation_id: str) -> int:
        return await asyncio.to_thread(self._latest_message_id, conversation_id)

    def _latest_message_id(self, conversation_id: str) -> int:
        try:
            with self._persistence.open_reader(self._hermes_home) as store:
                session_id = _find_conversation_session_id(store, conversation_id)
                if session_id is None:
                    return 0
                latest = store.queries.transcript(latest=True, limit=1)
                rows = store.messages.read_transcript(session_id, latest)
                return rows[-1].id if rows else 0
        except FileNotFoundError:
            return 0
        except OSError as exc:
            _LOGGER.warning(
                "failed to read Hermes watermark for %s: %s", conversation_id, exc
            )
            return 0

    async def find_recent_messages(
        self, conversation_id: str, *, after_id: int = 0
    ) -> tuple[chat_domain.PersistedMessage, ...]:
        return await asyncio.to_thread(
            self._read_recent_sync, conversation_id, after_id
        )

    def _read_recent_sync(
        self, conversation_id: str, after_id: int
    ) -> tuple[chat_domain.PersistedMessage, ...]:
        try:
            with self._persistence.open_reader(self._hermes_home) as store:
                _, messages = hermes_history_store.read_visible_history_in_store(
                    store, conversation_id, after_id=after_id
                )
        except FileNotFoundError:
            return ()
        except OSError as exc:
            _LOGGER.warning(
                "failed to read Hermes transcript for conversation %s: %s",
                conversation_id,
                exc,
            )
            return ()
        if messages is None:
            return ()
        visible = hermes_persistence.without_inbox_quote(
            conversation_id, messages, self._lookup_card
        )
        return tuple(
            _persisted_message(row) for row in visible if row.message_id > after_id
        )

    async def append_media_reply(
        self, conversation_id: str, content: str, timestamp_ms: int
    ) -> chat_domain.PersistedMessage:
        return await asyncio.to_thread(
            self._append_media_reply_sync, conversation_id, content, timestamp_ms
        )

    def _append_media_reply_sync(
        self, conversation_id: str, content: str, timestamp_ms: int
    ) -> chat_domain.PersistedMessage:
        with self._persistence.open_writer(self._hermes_home) as store:
            session_id = _find_conversation_session_id(store, conversation_id)
            append = getattr(store.messages, "append", None)
            if session_id is None or not callable(append):
                raise chat_domain.GatewayUnavailableError
            row_id = append(
                session_id,
                self._persistence.new_message(
                    role="assistant", content=content, timestamp=timestamp_ms / 1000
                ),
            )
        return chat_domain.PersistedMessage(
            message_id=int(row_id),
            role=chat_domain.MessageRole.ASSISTANT,
            content=content,
            timestamp_ms=timestamp_ms,
        )

    def resolve_conversation_id(self, session_id: str) -> str | None:
        if not session_id:
            return None
        try:
            with self._persistence.open_reader(self._hermes_home) as store:
                return _resolve_session_conversation_id(store, session_id)
        except FileNotFoundError:
            return None
        except OSError as exc:
            _LOGGER.warning(
                "failed to resolve Hermes session %s to Apollo conversation: %s",
                session_id,
                exc,
            )
            return None


def _find_conversation_session_id(
    store: hermes_persistence.Store,
    conversation_id: str,
) -> str | None:
    entries = store.sessions.list_gateway_sessions(
        platform=plugin_config.PLUGIN_NAME,
        active_only=True,
    )
    for entry in entries:
        session = entry.session
        if conversation_id in (session.chat_id, session.thread_id):
            return session.session_id
    return None


def _resolve_session_conversation_id(
    store: hermes_persistence.Store,
    session_id: str,
) -> str | None:
    record = store.sessions.get(session_id)
    if record is None:
        return None
    return hermes_persistence.extract_session_conversation_id(record)


def _persisted_message(row: history.HistoryMessage) -> chat_domain.PersistedMessage:
    return chat_domain.PersistedMessage(
        message_id=row.message_id,
        role=row.role,
        content=row.content,
        timestamp_ms=row.timestamp_ms,
        platform_message_id=row.client_message_id,
        is_steering=row.is_steering,
        steps=row.steps,
        merged_client_message_ids=row.merged_client_message_ids,
        steering_lines=row.steering_lines,
    )
