from __future__ import annotations

import asyncio
import importlib
import logging
from typing import TYPE_CHECKING

from apollo_plugin import config as plugin_config
from apollo_plugin.chat import domain as chat_domain
from apollo_plugin.chat import hermes_persistence

if TYPE_CHECKING:
    import pathlib
    from collections.abc import Callable, Sequence

    from apollo_plugin.inbox import domain as inbox_domain

_LOGGER = logging.getLogger(__name__)
PersistenceHandle = hermes_persistence.PersistenceHandle


class HermesTranscriptReader:
    def __init__(
        self,
        hermes_home: pathlib.Path,
        *,
        persistence_opener: hermes_persistence.PersistenceOpener | None = None,
        lookup_card: Callable[[str], inbox_domain.InboxCard | None] | None = None,
        transcript_read_factory: Callable[..., object] | None = None,
    ) -> None:
        self._hermes_home = hermes_home
        self._persistence_opener = persistence_opener
        self._lookup_card = lookup_card
        self._transcript_read_factory = transcript_read_factory

    async def find_recent_messages(
        self,
        conversation_id: str,
        *,
        limit: int = chat_domain.DEFAULT_TRANSCRIPT_LOOKUP_LIMIT,
    ) -> tuple[chat_domain.PersistedMessage, ...]:
        return await asyncio.to_thread(
            self._read_recent_sync,
            conversation_id,
            limit,
        )

    def _read_recent_sync(
        self,
        conversation_id: str,
        limit: int,
    ) -> tuple[chat_domain.PersistedMessage, ...]:
        opener = hermes_persistence.resolve_persistence_reader_opener(
            self._persistence_opener,
        )
        if opener is None:
            return ()
        if self._persistence_opener is None and not hermes_persistence.state_db_exists(
            self._hermes_home
        ):
            return ()

        transcript_read_cls = (
            self._transcript_read_factory
            if self._transcript_read_factory is not None
            else hermes_persistence.load_transcript_read_class()
        )
        try:
            with opener(self._hermes_home) as store:
                session_id = _find_conversation_session_id(store, conversation_id)
                if session_id is None:
                    return ()
                raw_rows = _read_session_rows(
                    store,
                    session_id,
                    limit=limit,
                    transcript_read_cls=transcript_read_cls,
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

        messages = tuple(
            mapped
            for row in raw_rows
            if (mapped := _map_transcript_row(row, conversation_id)) is not None
        )
        return hermes_persistence.without_inbox_quote(
            conversation_id, messages, self._lookup_card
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
        opener = hermes_persistence.resolve_persistence_writer_opener()
        if opener is None:
            raise chat_domain.GatewayUnavailableError
        messages = importlib.import_module("persistence.conversation.messages")
        with opener(self._hermes_home) as store:
            session_id = _find_conversation_session_id(store, conversation_id)
            append = getattr(store.messages, "append", None)
            if session_id is None or not callable(append):
                raise chat_domain.GatewayUnavailableError
            row_id = append(
                session_id,
                messages.NewMessage(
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
        opener = hermes_persistence.resolve_persistence_reader_opener(
            self._persistence_opener,
        )
        if opener is None:
            return None
        if self._persistence_opener is None and not hermes_persistence.state_db_exists(
            self._hermes_home
        ):
            return None
        try:
            with opener(self._hermes_home) as store:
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


def _read_session_rows(
    store: PersistenceHandle,
    session_id: object,
    *,
    limit: int,
    transcript_read_cls: Callable[..., object] | None,
) -> Sequence[object]:
    if transcript_read_cls is not None:
        return store.messages.read_transcript(
            session_id,
            transcript_read_cls(limit=limit, latest=True),
        )
    return store.messages.read_transcript(session_id)[-limit:]


def _find_conversation_session_id(
    store: PersistenceHandle,
    conversation_id: str,
) -> object | None:
    entries = store.sessions.list_gateway_sessions(
        platform=plugin_config.PLUGIN_NAME,
        active_only=True,
    )
    for entry in entries:
        session = getattr(entry, "session", entry)
        chat_id = getattr(session, "chat_id", None)
        thread_id = getattr(session, "thread_id", None)
        if conversation_id in (chat_id, thread_id):
            return getattr(session, "session_id", None)
    return None


def _resolve_session_conversation_id(
    store: PersistenceHandle,
    session_id: str,
) -> str | None:
    get_session = getattr(store.sessions, "get", None)
    if callable(get_session):
        record = get_session(session_id)
        if record is not None:
            return hermes_persistence.extract_session_conversation_id(record)

    entries = store.sessions.list_gateway_sessions(
        platform=plugin_config.PLUGIN_NAME,
        active_only=True,
    )
    for entry in entries:
        session = getattr(entry, "session", entry)
        if getattr(session, "session_id", None) == session_id:
            return hermes_persistence.extract_session_conversation_id(session)
    return None


def _map_transcript_row(
    row: object, conversation_id: str
) -> chat_domain.PersistedMessage | None:
    raw_role = getattr(row, "role", None)
    if raw_role == chat_domain.MessageRole.USER.value:
        role = chat_domain.MessageRole.USER
    elif raw_role == chat_domain.MessageRole.ASSISTANT.value:
        role = chat_domain.MessageRole.ASSISTANT
    else:
        return None

    raw_id = getattr(row, "id", None)
    if raw_id is None:
        return None

    raw_timestamp = getattr(row, "timestamp", None)
    timestamp_ms = (
        round(float(raw_timestamp) * 1000)
        if isinstance(raw_timestamp, (int, float))
        else 0
    )
    platform_message_id = getattr(row, "platform_message_id", None)
    content = hermes_persistence.extract_text_content(getattr(row, "content", None))
    steer = hermes_persistence.read_steering_message(row, content, conversation_id)
    if steer and steer.client_ids:
        platform_message_id = steer.client_ids[0]
    return chat_domain.PersistedMessage(
        message_id=int(raw_id),
        role=role,
        content=steer.text if steer else content,
        merged_client_message_ids=steer.client_ids[1:] if steer else (),
        steering_lines=steer.steering_lines if steer else (),
        is_steering=steer is not None,
        timestamp_ms=timestamp_ms,
        platform_message_id=(
            str(platform_message_id) if platform_message_id is not None else None
        ),
    )
