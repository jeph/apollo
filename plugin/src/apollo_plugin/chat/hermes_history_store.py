from __future__ import annotations

import asyncio
import dataclasses
import json
import logging
from collections.abc import Mapping, Sequence
from typing import TYPE_CHECKING

from apollo_plugin.chat import (
    activity,
    conversations,
    hermes_media,
    hermes_persistence,
    history,
)
from apollo_plugin.chat import attachments as media
from apollo_plugin.chat import domain as chat_domain

if TYPE_CHECKING:
    import pathlib
    from collections.abc import Callable

    from apollo_plugin.inbox import domain as inbox_domain

_LOGGER = logging.getLogger(__name__)
_TERMINAL_TOOL_NAME = "terminal"


class HermesHistoryStore:
    def __init__(
        self,
        hermes_home: pathlib.Path,
        *,
        reader_opener: hermes_persistence.PersistenceOpener | None = None,
        attachment_store: media.Store | None = None,
        lookup_card: Callable[[str], inbox_domain.InboxCard | None] | None = None,
        transcript_types: tuple[Callable[..., object], object] | None = None,
    ) -> None:
        self.hermes_home = hermes_home
        self._reader_opener = reader_opener
        self._attachments = attachment_store
        self._lookup_card = lookup_card
        self._transcript_types = transcript_types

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
            self.hermes_home,
        ):
            return None

        try:
            with opener(self.hermes_home) as store:
                _, messages = read_visible_history_in_store(
                    store,
                    conversation_id,
                    transcript_types=self._transcript_types,
                )
            if messages is None:
                return None
            visible = hermes_persistence.without_inbox_quote(
                conversation_id, messages, self._lookup_card
            )
            if not self._attachments:
                return visible
            saved = self._attachments.list_messages(conversation_id)
            return tuple(_with_attachments(message, saved.get) for message in visible)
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

    def latest_preview(
        self, conversation_id: str, messages: tuple[history.HistoryMessage, ...]
    ) -> str:
        message = messages[-1]
        if len(messages) == 1:
            message = hermes_persistence.without_inbox_quote(
                conversation_id, messages, self._lookup_card
            )[0]
        if self._attachments is not None:
            lookup = self._attachments.lookup
            message = _with_attachments(
                message, lambda key: lookup(conversation_id, key)
            )
        if hermes_media.is_voice_message(message.attachments, message.content):
            return "Voice message"
        if message.attachments and not message.content.strip():
            return conversations.message_preview(message.attachments[0].name)
        return conversations.message_preview(message.content)


def _with_attachments(
    message: history.HistoryMessage, lookup: Callable[[str], media.Message | None]
) -> history.HistoryMessage:
    key = (
        media.assistant_key(message.message_id)
        if message.role is chat_domain.MessageRole.ASSISTANT
        else media.user_key(message.client_message_id or "")
    )
    original = lookup(key)
    if not original:
        return message
    return dataclasses.replace(
        message, content=original.text, attachments=original.attachments
    )


def read_visible_history_in_store(
    store: hermes_persistence.PersistenceHandle,
    conversation_id: str,
    *,
    gateway_entries: Sequence[object] | None = None,
    after_id: int | None = None,
    transcript_types: tuple[Callable[..., object], object] | None = None,
) -> tuple[bool, tuple[history.HistoryMessage, ...] | None]:
    with hermes_persistence.enter_read_snapshot(store):
        sessions = hermes_persistence.collect_conversation_sessions(
            store,
            conversation_id,
            gateway_entries=gateway_entries,
        )
        if not sessions:
            return False, None
        saw_any_raw_row, stored_rows = _collect_stored_rows(
            store,
            sessions,
            conversation_id=conversation_id,
            after_id=after_id if len(sessions) == 1 else None,
            transcript_types=transcript_types,
        )
    return saw_any_raw_row, history.project_visible_history(stored_rows)


def _collect_stored_rows(
    store: hermes_persistence.PersistenceHandle,
    sessions: Sequence[object],
    *,
    conversation_id: str,
    after_id: int | None,
    transcript_types: tuple[Callable[..., object], object] | None = None,
) -> tuple[bool, list[history.StoredTranscriptRow]]:
    saw_any_raw_row = False
    stored_rows: list[history.StoredTranscriptRow] = []
    transcript_read_factory, transcript_view_all = transcript_types or (None, None)
    for session_index, session in enumerate(sessions):
        session_id = getattr(session, "session_id", None)
        if not isinstance(session_id, str) or not session_id:
            continue
        raw_rows = hermes_persistence.read_session_all_rows(
            store,
            session_id,
            after_id=after_id,
            transcript_read_factory=transcript_read_factory,
            transcript_view_all=transcript_view_all,
        )
        if raw_rows:
            saw_any_raw_row = True
        stored_rows.extend(
            mapped
            for raw_row in raw_rows
            if (
                mapped := map_raw_transcript_row(
                    raw_row,
                    session_index=session_index,
                    conversation_id=conversation_id,
                )
            )
            is not None
        )
    return saw_any_raw_row, stored_rows


def map_raw_transcript_row(
    row: object,
    *,
    session_index: int,
    conversation_id: str,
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
    raw_content = getattr(row, "content", None)
    raw_tool_calls = getattr(row, "tool_calls", None)
    tool_call_uid_map = _parse_tool_call_uid_map(getattr(row, "tool_call_uids", None))
    tool_calls = _parse_tool_calls(raw_tool_calls, tool_call_uid_map=tool_call_uid_map)
    has_tool_calls = bool(raw_tool_calls) or bool(tool_calls)
    tool_name = _optional_nonempty_str(getattr(row, "tool_name", None))
    tool_failed, tool_error = (
        detect_hermes_tool_result_failure(tool_name, raw_content)
        if raw_role == "tool"
        else (False, None)
    )
    content = _extract_row_content(raw_role, raw_content)
    steer = hermes_persistence.read_steering_message(row, content, conversation_id)
    if (
        platform_message_id is None
        and steer is None
        and raw_role
        in (chat_domain.MessageRole.USER, chat_domain.MessageRole.ASSISTANT)
        and hermes_persistence.is_lcm_context(content)
    ):
        model_only = True
    if steer:
        content = steer.text
        if steer.client_ids:
            platform_message_id = steer.client_ids[0]
    if raw_role == chat_domain.MessageRole.ASSISTANT:
        content = hermes_media.without_media_directives(content)

    return history.StoredTranscriptRow(
        row_id=raw_id,
        session_index=session_index,
        role=raw_role,
        content=content,
        timestamp_ms=timestamp_ms,
        visibility=_map_row_visibility(row),
        message_uid=message_uid,
        platform_message_id=platform_message_id,
        compressed_summary=bool(getattr(row, "compressed_summary", False)),
        display_kind=history.STEER_DISPLAY_KIND
        if steer and display_kind is None
        else display_kind,
        merged_client_message_ids=steer.client_ids[1:] if steer else (),
        steering_lines=steer.steering_lines if steer else (),
        model_only=model_only,
        has_tool_calls=has_tool_calls,
        reasoning=_extract_reasoning_text(row),
        tool_calls=tool_calls,
        tool_call_id=_optional_nonempty_str(getattr(row, "tool_call_id", None)),
        tool_call_uid=_optional_nonempty_str(getattr(row, "tool_call_uid", None)),
        tool_name=tool_name,
        tool_failed=tool_failed,
        tool_error=tool_error,
    )


def detect_hermes_tool_result_failure(
    tool_name: str | None,
    raw_content: object,
) -> tuple[bool, str | None]:
    payload = _parse_tool_result_object(raw_content)
    if payload is None:
        return False, None

    user_summary = _trimmed_nonempty_str(payload.get("user_summary"))
    if user_summary is not None:
        return True, activity.normalize_error_message(user_summary)

    if tool_name == _TERMINAL_TOOL_NAME or (
        tool_name is None and "exit_code" in payload
    ):
        return _detect_terminal_failure(payload)

    return _detect_generic_json_failure(payload)


def _parse_tool_result_object(raw_content: object) -> dict[str, object] | None:
    if isinstance(raw_content, Mapping):
        return {str(key): value for key, value in raw_content.items()}
    text = hermes_persistence.extract_text_content(raw_content)
    stripped = text.strip()
    if not stripped.startswith("{"):
        return None
    try:
        loaded = json.loads(stripped)
    except (json.JSONDecodeError, ValueError):
        return None
    if isinstance(loaded, dict):
        return {str(key): value for key, value in loaded.items()}
    return None


def _detect_terminal_failure(
    payload: Mapping[str, object],
) -> tuple[bool, str | None]:
    exit_code = payload.get("exit_code")
    if not isinstance(exit_code, int) or isinstance(exit_code, bool) or exit_code == 0:
        return False, None
    error_text = _trimmed_nonempty_str(payload.get("error"))
    if error_text is not None:
        return True, activity.normalize_error_message(error_text)
    return True, f"exit {exit_code}"


def _detect_generic_json_failure(
    payload: Mapping[str, object],
) -> tuple[bool, str | None]:
    explicit_error = _trimmed_nonempty_str(payload.get("error"))
    if explicit_error is not None:
        return True, activity.normalize_error_message(explicit_error)

    if payload.get("success") is False:
        fallback = _trimmed_nonempty_str(payload.get("message")) or "Tool failed"
        return True, activity.normalize_error_message(fallback)

    return False, None


def _trimmed_nonempty_str(value: object) -> str | None:
    if not isinstance(value, str):
        return None
    stripped = value.strip()
    return stripped or None


def _extract_row_content(raw_role: str, raw_content: object) -> str:
    text = hermes_persistence.extract_text_content(raw_content)
    if text or raw_role != "tool" or raw_content is None:
        return text
    return activity.serialize_tool_payload(raw_content) or ""


def _extract_reasoning_text(row: object) -> str | None:
    parts: list[str] = []

    def _add(raw_value: object) -> None:
        text = _flatten_text(raw_value)
        if text and text not in parts:
            parts.append(text)

    _add(getattr(row, "reasoning", None))
    _add(getattr(row, "reasoning_content", None))
    _collect_reasoning_details(getattr(row, "reasoning_details", None), _add)
    if not parts:
        _collect_codex_reasoning(getattr(row, "codex_reasoning_items", None), _add)
    if not parts:
        _collect_thinking_content_blocks(getattr(row, "content", None), _add)
    if not parts:
        return None
    return activity.truncate_utf8_text("\n\n".join(parts))


def _collect_reasoning_details(
    raw_details: object,
    add: Callable[[object], None],
) -> None:
    decoded = _decode_json_if_str(raw_details)
    if not isinstance(decoded, list):
        return
    for item in decoded:
        if not isinstance(item, Mapping):
            continue
        for key in ("summary", "thinking", "content", "text"):
            value = item.get(key)
            if value is not None:
                add(value)
                break


def _collect_codex_reasoning(
    raw_items: object,
    add: Callable[[object], None],
) -> None:
    decoded = _decode_json_if_str(raw_items)
    if not isinstance(decoded, list):
        return
    for item in decoded:
        if not isinstance(item, Mapping) or item.get("type") != "reasoning":
            continue
        summary = item.get("summary")
        entries = (
            summary if isinstance(summary, list) else [summary or item.get("text")]
        )
        for entry in entries:
            add(entry.get("text") if isinstance(entry, Mapping) else entry)


def _collect_thinking_content_blocks(
    raw_content: object,
    add: Callable[[object], None],
) -> None:
    if not isinstance(raw_content, list):
        return
    for block in raw_content:
        if isinstance(block, Mapping) and block.get("type") == "thinking":
            add(block.get("thinking") or block.get("text"))


def _flatten_text(raw: object) -> str:
    if isinstance(raw, str):
        return raw.strip()
    if not isinstance(raw, list):
        return ""
    pieces: list[str] = []
    for item in raw:
        if isinstance(item, str):
            pieces.append(item)
        elif isinstance(item, Mapping):
            candidate = item.get("text") or item.get("thinking")
            if isinstance(candidate, str):
                pieces.append(candidate)
    return "".join(pieces).strip()


def _decode_json_if_str(raw: object) -> object:
    if not isinstance(raw, str):
        return raw
    stripped = raw.strip()
    if not stripped:
        return None
    try:
        return json.loads(stripped)
    except (json.JSONDecodeError, ValueError):
        return None


def _parse_tool_call_uid_map(raw: object) -> dict[str, list[str]]:
    decoded = _decode_json_if_str(raw)
    if not isinstance(decoded, Mapping):
        return {}
    result: dict[str, list[str]] = {}
    for key, value in decoded.items():
        if not isinstance(key, str) or not key:
            continue
        if isinstance(value, str) and value:
            result[key] = [value]
        elif isinstance(value, list):
            uids = [item for item in value if isinstance(item, str) and item]
            if uids:
                result[key] = uids
    return result


def _parse_tool_calls(
    raw: object,
    *,
    tool_call_uid_map: dict[str, list[str]],
) -> tuple[activity.ToolCallRecord, ...]:
    decoded = _decode_json_if_str(raw)
    if not isinstance(decoded, list):
        return ()

    consumed_counts: dict[str, int] = {}
    records: list[activity.ToolCallRecord] = []
    for entry in decoded:
        if not isinstance(entry, Mapping):
            continue
        record = _parse_single_tool_call(
            entry,
            tool_call_uid_map=tool_call_uid_map,
            consumed_counts=consumed_counts,
        )
        if record is not None:
            records.append(record)
    return tuple(records)


def _parse_single_tool_call(
    entry: Mapping[str, object],
    *,
    tool_call_uid_map: dict[str, list[str]],
    consumed_counts: dict[str, int],
) -> activity.ToolCallRecord | None:
    function_block = entry.get("function")
    if isinstance(function_block, Mapping):
        raw_name = function_block.get("name")
        raw_args = function_block.get("arguments")
    else:
        raw_name = entry.get("name")
        raw_args = entry.get("arguments")

    tool_name = _optional_nonempty_str(raw_name)
    if tool_name is None:
        return None
    call_id = _optional_nonempty_str(entry.get("id")) or _optional_nonempty_str(
        entry.get("call_id"),
    )
    call_uid = _resolve_tool_call_uid(
        call_id,
        tool_call_uid_map=tool_call_uid_map,
        consumed_counts=consumed_counts,
    )
    return activity.ToolCallRecord(
        tool_name=tool_name,
        call_id=call_id,
        call_uid=call_uid,
        arguments=activity.serialize_tool_payload(raw_args),
    )


def _resolve_tool_call_uid(
    call_id: str | None,
    *,
    tool_call_uid_map: dict[str, list[str]],
    consumed_counts: dict[str, int],
) -> str | None:
    if call_id is None:
        return None
    uids = tool_call_uid_map.get(call_id)
    if uids is None or not uids:
        return None
    idx = consumed_counts.get(call_id, 0)
    if idx >= len(uids):
        return None
    consumed_counts[call_id] = idx + 1
    return uids[idx]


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
