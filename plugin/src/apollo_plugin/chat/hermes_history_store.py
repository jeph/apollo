from __future__ import annotations

import asyncio
import logging
from typing import TYPE_CHECKING

from apollo_plugin.chat import domain as chat_domain
from apollo_plugin.chat import hermes_persistence, history

if TYPE_CHECKING:
    import pathlib
    from collections.abc import Callable, Sequence

_LOGGER = logging.getLogger(__name__)


class HermesHistoryStore:
    def __init__(
        self,
        hermes_home: pathlib.Path,
        *,
        reader_opener: hermes_persistence.PersistenceOpener | None = None,
        transcript_read_factory: Callable[..., object] | None = None,
        transcript_view_all: object = None,
    ) -> None:
        self._hermes_home = hermes_home
        self._reader_opener = reader_opener
        self._transcript_read_factory = transcript_read_factory
        self._transcript_view_all = transcript_view_all

    async def read_conversation_history(
        self,
        conversation_id: str,
    ) -> tuple[history.HistoryMessage, ...] | None:
        return await asyncio.to_thread(
            self._read_conversation_history_sync,
            conversation_id,
        )

    def _read_conversation_history_sync(
        self,
        conversation_id: str,
    ) -> tuple[history.HistoryMessage, ...] | None:
        opener = hermes_persistence.resolve_persistence_reader_opener(
            self._reader_opener,
        )
        if opener is None:
            msg = "Hermes persistence store is unavailable"
            raise chat_domain.GatewayUnavailableError(msg)
        if self._reader_opener is None and not hermes_persistence.state_db_exists(
            self._hermes_home,
        ):
            return None

        try:
            with opener(self._hermes_home) as store:
                return read_conversation_history_in_store(
                    store,
                    conversation_id,
                    transcript_read_factory=self._transcript_read_factory,
                    transcript_view_all=self._transcript_view_all,
                )
        except FileNotFoundError:
            return None
        except OSError as exc:
            _LOGGER.warning(
                "failed to read Hermes history for conversation %s: %s",
                conversation_id,
                exc,
            )
            msg = f"failed to read history for conversation {conversation_id!r}: {exc}"
            raise chat_domain.GatewayUnavailableError(msg) from exc


def read_conversation_history_in_store(
    store: hermes_persistence.PersistenceHandle,
    conversation_id: str,
    *,
    transcript_read_factory: Callable[..., object] | None = None,
    transcript_view_all: object = None,
) -> tuple[history.HistoryMessage, ...] | None:
    with hermes_persistence.enter_read_snapshot(store):
        sessions = hermes_persistence.collect_conversation_sessions(
            store,
            conversation_id,
        )
        if not sessions:
            return None
        _, stored_rows = _collect_stored_rows(
            store,
            sessions,
            transcript_read_factory=transcript_read_factory,
            transcript_view_all=transcript_view_all,
        )
    return history.project_visible_history(stored_rows)


def read_latest_visible_message_id_in_store(
    store: hermes_persistence.PersistenceHandle,
    conversation_id: str,
    *,
    gateway_entries: Sequence[object] | None = None,
) -> tuple[bool, int | None]:
    with hermes_persistence.enter_read_snapshot(store):
        sessions = hermes_persistence.collect_conversation_sessions(
            store,
            conversation_id,
            gateway_entries=gateway_entries,
        )
        if not sessions:
            return False, None
        saw_any_raw_row, stored_rows = _collect_stored_rows(store, sessions)
    if not saw_any_raw_row:
        return False, None
    projected = history.project_visible_history(stored_rows)
    if not projected:
        return True, None
    return True, projected[-1].message_id


def _collect_stored_rows(
    store: hermes_persistence.PersistenceHandle,
    sessions: Sequence[object],
    *,
    transcript_read_factory: Callable[..., object] | None = None,
    transcript_view_all: object = None,
) -> tuple[bool, list[history.StoredTranscriptRow]]:
    saw_any_raw_row = False
    stored_rows: list[history.StoredTranscriptRow] = []
    for session_index, session in enumerate(sessions):
        session_id = getattr(session, "session_id", None)
        if not isinstance(session_id, str) or not session_id:
            continue
        raw_rows = hermes_persistence.read_session_all_rows(
            store,
            session_id,
            transcript_read_factory=transcript_read_factory,
            transcript_view_all=transcript_view_all,
        )
        if raw_rows:
            saw_any_raw_row = True
        stored_rows.extend(
            mapped
            for raw_row in raw_rows
            if (mapped := map_raw_transcript_row(raw_row, session_index=session_index))
            is not None
        )
    return saw_any_raw_row, stored_rows


def map_raw_transcript_row(
    row: object,
    *,
    session_index: int,
) -> history.StoredTranscriptRow | None:
    raw_id = getattr(row, "id", None)
    if not isinstance(raw_id, int) or isinstance(raw_id, bool) or raw_id <= 0:
        return None
    raw_role = getattr(row, "role", None)
    if not isinstance(raw_role, str) or not raw_role:
        return None

    timestamp_ms = (
        hermes_persistence.epoch_seconds_to_ms(getattr(row, "timestamp", None)) or 0
    )
    message_uid = _optional_nonempty_str(getattr(row, "message_uid", None))
    platform_message_id = _optional_nonempty_str(
        getattr(row, "platform_message_id", None),
    )
    display_kind = _optional_nonempty_str(getattr(row, "display_kind", None))
    raw_metadata = getattr(row, "display_metadata", None)
    model_only = (
        bool(raw_metadata.get("model_only", False))
        if isinstance(raw_metadata, dict)
        else False
    )
    raw_tool_calls = getattr(row, "tool_calls", None)
    has_tool_calls = bool(raw_tool_calls)

    return history.StoredTranscriptRow(
        row_id=raw_id,
        session_index=session_index,
        role=raw_role,
        content=hermes_persistence.extract_text_content(getattr(row, "content", None)),
        timestamp_ms=timestamp_ms,
        visibility=_map_row_visibility(row),
        message_uid=message_uid,
        platform_message_id=platform_message_id,
        compressed_summary=bool(getattr(row, "compressed_summary", False)),
        display_kind=display_kind,
        model_only=model_only,
        has_tool_calls=has_tool_calls,
    )


def _optional_nonempty_str(value: object) -> str | None:
    if isinstance(value, str) and value:
        return value
    return None


def _parse_declared_visibility(raw_visibility: object) -> history.RowVisibility | None:
    if raw_visibility is None:
        return None
    raw_value: object = getattr(raw_visibility, "value", raw_visibility)
    if not isinstance(raw_value, str):
        return None
    normalized = raw_value.strip().lower()
    for candidate in history.RowVisibility:
        if candidate.value == normalized:
            return candidate
    return None


def _map_row_visibility(row: object) -> history.RowVisibility:
    declared = _parse_declared_visibility(getattr(row, "visibility", None))
    if declared is not None:
        return declared

    raw_active = getattr(row, "active", None)
    if raw_active is not None and not bool(raw_active):
        if bool(getattr(row, "compacted", False)):
            return history.RowVisibility.COMPACTION_ARCHIVED
        return history.RowVisibility.REWOUND

    return history.RowVisibility.ACTIVE
