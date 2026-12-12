from __future__ import annotations

import asyncio
import importlib
import logging
from typing import TYPE_CHECKING, Protocol, cast

from apollo_plugin import config as plugin_config
from apollo_plugin.chat import domain as chat_domain

if TYPE_CHECKING:
    import contextlib
    import pathlib
    from collections.abc import Callable, Sequence

_LOGGER = logging.getLogger(__name__)
_HERMES_STATE_DB_FILENAME = "state.db"


class _SessionStoreHandle(Protocol):
    def list_gateway_sessions(
        self,
        *,
        platform: str | None = None,
        active_only: bool = True,
    ) -> Sequence[object]: ...


class _MessageStoreHandle(Protocol):
    def read_transcript(
        self,
        session_id: object,
        *args: object,
    ) -> Sequence[object]: ...


class PersistenceHandle(Protocol):
    @property
    def sessions(self) -> _SessionStoreHandle: ...

    @property
    def messages(self) -> _MessageStoreHandle: ...


class HermesTranscriptReader:
    def __init__(
        self,
        hermes_home: pathlib.Path,
        *,
        persistence_opener: (
            Callable[
                [pathlib.Path],
                contextlib.AbstractContextManager[PersistenceHandle],
            ]
            | None
        ) = None,
        transcript_read_factory: Callable[..., object] | None = None,
    ) -> None:
        self._hermes_home = hermes_home
        self._persistence_opener = persistence_opener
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
        opener = self._resolve_opener()
        if opener is None:
            return ()
        if (
            self._persistence_opener is None
            and not (self._hermes_home / _HERMES_STATE_DB_FILENAME).is_file()
        ):
            return ()

        transcript_read_cls = (
            self._transcript_read_factory
            if self._transcript_read_factory is not None
            else _load_transcript_read_class()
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

        return tuple(
            mapped
            for row in raw_rows
            if (mapped := _map_transcript_row(row)) is not None
        )

    def resolve_conversation_id(self, session_id: str) -> str | None:
        if not session_id:
            return None
        opener = self._resolve_opener()
        if opener is None:
            return None
        if (
            self._persistence_opener is None
            and not (self._hermes_home / _HERMES_STATE_DB_FILENAME).is_file()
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

    def _resolve_opener(
        self,
    ) -> (
        Callable[
            [pathlib.Path],
            contextlib.AbstractContextManager[PersistenceHandle],
        ]
        | None
    ):
        if self._persistence_opener is not None:
            return self._persistence_opener
        try:
            module = importlib.import_module("persistence_assembly")
        except ImportError:
            return None
        raw_opener = getattr(module, "open_persistence_reader", None)
        if not callable(raw_opener):
            return None

        def _open(
            path: pathlib.Path,
        ) -> contextlib.AbstractContextManager[PersistenceHandle]:
            return cast(
                "contextlib.AbstractContextManager[PersistenceHandle]",
                raw_opener(path),
            )

        return _open


def _load_transcript_read_class() -> Callable[..., object] | None:
    try:
        module = importlib.import_module("persistence.conversation.messages")
    except ImportError:
        return None
    candidate = getattr(module, "TranscriptRead", None)
    return candidate if callable(candidate) else None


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


def _extract_session_conversation_id(session: object) -> str | None:
    raw_source = getattr(session, "source", None)
    if (
        isinstance(raw_source, str)
        and raw_source
        and raw_source.lower() != plugin_config.PLUGIN_NAME
    ):
        return None
    chat_id = getattr(session, "chat_id", None)
    if isinstance(chat_id, str) and chat_id:
        return chat_id
    thread_id = getattr(session, "thread_id", None)
    if isinstance(thread_id, str) and thread_id:
        return thread_id
    return None


def _resolve_session_conversation_id(
    store: PersistenceHandle,
    session_id: str,
) -> str | None:
    get_session = getattr(store.sessions, "get", None)
    if callable(get_session):
        record = get_session(session_id)
        if record is not None:
            return _extract_session_conversation_id(record)

    entries = store.sessions.list_gateway_sessions(
        platform=plugin_config.PLUGIN_NAME,
        active_only=True,
    )
    for entry in entries:
        session = getattr(entry, "session", entry)
        if getattr(session, "session_id", None) == session_id:
            return _extract_session_conversation_id(session)
    return None


def _map_transcript_row(row: object) -> chat_domain.PersistedMessage | None:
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
    return chat_domain.PersistedMessage(
        message_id=int(raw_id),
        role=role,
        content=_extract_text_content(getattr(row, "content", None)),
        timestamp_ms=timestamp_ms,
        platform_message_id=(
            str(platform_message_id) if platform_message_id is not None else None
        ),
    )


def _extract_text_content(raw_content: object) -> str:
    if isinstance(raw_content, str):
        return raw_content
    if not isinstance(raw_content, list):
        return ""
    parts: list[str] = []
    for item in raw_content:
        if isinstance(item, str):
            parts.append(item)
        elif isinstance(item, dict) and isinstance(item.get("text"), str):
            parts.append(item["text"])
    return "".join(parts)
