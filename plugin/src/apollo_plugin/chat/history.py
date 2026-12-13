from __future__ import annotations

import collections
import dataclasses
import enum
import hashlib
import unicodedata
from typing import TYPE_CHECKING, Protocol

from apollo_plugin.chat import activity, conversations
from apollo_plugin.chat import attachments as media
from apollo_plugin.chat import domain as chat_domain

if TYPE_CHECKING:
    from collections.abc import Iterable, Sequence

DEFAULT_HISTORY_PAGE_SIZE = 50
MAX_HISTORY_PAGE_SIZE = 200
MAX_FINGERPRINT_LENGTH = 128
FINGERPRINT_VERSION = "v2"

STEER_DISPLAY_KIND = "steer"
_HIDDEN_DISPLAY_KIND = "hidden"
_TOOL_ROLE = "tool"


class RowVisibility(enum.StrEnum):
    ACTIVE = "active"
    COMPACTION_ARCHIVED = "compaction_archived"
    REWOUND = "rewound"


@dataclasses.dataclass(frozen=True)
class StoredTranscriptRow:
    row_id: int
    session_index: int
    role: str
    content: str
    timestamp_ms: int
    visibility: RowVisibility = RowVisibility.ACTIVE
    message_uid: str | None = None
    platform_message_id: str | None = None
    compressed_summary: bool = False
    display_kind: str | None = None
    merged_client_message_ids: tuple[str, ...] = ()
    steering_lines: tuple[int, ...] = ()
    model_only: bool = False
    has_tool_calls: bool = False
    reasoning: str | None = None
    tool_calls: tuple[activity.ToolCallRecord, ...] = ()
    tool_call_id: str | None = None
    tool_call_uid: str | None = None
    tool_name: str | None = None
    tool_failed: bool = False
    tool_error: str | None = None


@dataclasses.dataclass(frozen=True)
class HistoryMessage:
    message_id: int
    role: chat_domain.MessageRole
    content: str
    timestamp_ms: int
    client_message_id: str | None = None
    steps: tuple[activity.ActivityStep, ...] = ()
    attachments: tuple[media.Attachment, ...] = ()
    is_steering: bool = False
    merged_client_message_ids: tuple[str, ...] = ()
    steering_lines: tuple[int, ...] = ()


@dataclasses.dataclass(frozen=True)
class HistoryRequest:
    conversation_id: str
    after_id: int | None = None
    before_id: int | None = None
    limit: int | None = None
    fingerprint: str | None = None


@dataclasses.dataclass(frozen=True)
class HistoryPage:
    conversation_id: str
    messages: tuple[HistoryMessage, ...]
    has_more: bool
    unchanged: bool
    fingerprint: str


@dataclasses.dataclass(frozen=True)
class _ValidatedHistoryRequest:
    conversation_id: str
    after_id: int | None
    before_id: int | None
    limit: int
    fingerprint: str | None


class HistoryStore(Protocol):
    async def read_conversation_history(
        self,
        conversation_id: str,
    ) -> tuple[HistoryMessage, ...] | None: ...


def compute_page_fingerprint(messages: Sequence[HistoryMessage]) -> str:
    hasher = hashlib.sha256()
    for message in messages:
        content_bytes = message.content.encode("utf-8")
        header = (
            f"{message.message_id}:{message.role.value}:{len(content_bytes)}:"
        ).encode("ascii")
        hasher.update(header)
        hasher.update(content_bytes)
        hasher.update(f":{len(message.steps)}\n".encode("ascii"))
        for count in message.steering_lines:
            hasher.update(f"steer:{count}\n".encode("ascii"))
        for step in message.steps:
            _update_step_fingerprint(hasher, step)
        for attachment in message.attachments:
            hasher.update(
                b"inline_image:" if attachment.inline_image else b"attachment:"
            )
            _update_length_prefixed(hasher, attachment.id)
            _update_length_prefixed(hasher, attachment.name)
            _update_length_prefixed(hasher, attachment.mime_type)
            hasher.update(f":{attachment.size_bytes}\n".encode("ascii"))
    return f"{FINGERPRINT_VERSION}:{hasher.hexdigest()}"


def _update_step_fingerprint(
    hasher: hashlib._Hash,
    step: activity.ActivityStep,
) -> None:
    hasher.update(b"step:")
    _update_length_prefixed(hasher, step.step_id)
    duration_part = "-" if step.duration_ms is None else str(step.duration_ms)
    hasher.update(
        f":{step.kind.value}:{step.status.value}:{duration_part}:".encode("ascii"),
    )
    for field_value in (
        step.text,
        step.tool_name,
        step.arguments,
        step.result,
        step.error,
    ):
        _update_optional_length_prefixed(hasher, field_value)
        hasher.update(b":")
    hasher.update(b"\n")


def _update_length_prefixed(hasher: hashlib._Hash, value: str) -> None:
    encoded = value.encode("utf-8")
    hasher.update(f"{len(encoded)}:".encode("ascii"))
    hasher.update(encoded)


def _update_optional_length_prefixed(
    hasher: hashlib._Hash,
    value: str | None,
) -> None:
    if value is None:
        hasher.update(b"-")
        return
    _update_length_prefixed(hasher, value)


@dataclasses.dataclass(frozen=True)
class _LogicalTranscriptRow:
    message_id: int
    role: str
    content: str
    timestamp_ms: int
    client_message_id: str | None
    merged_client_message_ids: tuple[str, ...]
    steering_lines: tuple[int, ...]
    is_steering: bool
    has_tool_calls: bool
    reasoning: str | None
    tool_calls: tuple[activity.ToolCallRecord, ...]
    tool_call_id: str | None
    tool_call_uid: str | None
    tool_name: str | None
    tool_failed: bool
    tool_error: str | None


class _TurnStepAccumulator:
    def __init__(self) -> None:
        self._steps: list[activity.ActivityStep] = []
        self._used_step_ids: set[str] = set()
        self._pending_by_uid: dict[str, int] = {}
        self._pending_by_call_id: dict[str, collections.deque[int]] = {}

    def clear(self) -> None:
        self._steps.clear()
        self._used_step_ids.clear()
        self._pending_by_uid.clear()
        self._pending_by_call_id.clear()

    def drain(self) -> tuple[activity.ActivityStep, ...]:
        steps = tuple(self._steps)
        self.clear()
        return steps

    def add_thought(
        self,
        *,
        step_id: str,
        text: str,
        timestamp_ms: int,
    ) -> None:
        trimmed = text.strip()
        if not trimmed:
            return
        unique_id = self._allocate_step_id(step_id)
        self._steps.append(
            activity.ActivityStep(
                step_id=unique_id,
                kind=activity.StepKind.THOUGHT,
                status=activity.StepStatus.COMPLETED,
                timestamp_ms=timestamp_ms,
                text=activity.truncate_utf8_text(trimmed),
            ),
        )

    def add_tool_call(
        self,
        *,
        row_id: int,
        index: int,
        tool_call: activity.ToolCallRecord,
        timestamp_ms: int,
    ) -> None:
        candidate_id = tool_call.call_id or f"row-{row_id}-tool-{index}"
        unique_id = self._allocate_step_id(candidate_id)
        step_index = len(self._steps)
        self._steps.append(
            activity.ActivityStep(
                step_id=unique_id,
                kind=activity.StepKind.TOOL,
                status=activity.StepStatus.COMPLETED,
                timestamp_ms=timestamp_ms,
                tool_name=tool_call.tool_name,
                arguments=tool_call.arguments,
            ),
        )
        if tool_call.call_uid is not None and tool_call.call_uid:
            self._pending_by_uid[tool_call.call_uid] = step_index
        if tool_call.call_id is not None and tool_call.call_id:
            self._pending_by_call_id.setdefault(
                tool_call.call_id,
                collections.deque(),
            ).append(step_index)

    def apply_tool_result(self, row: _LogicalTranscriptRow) -> None:
        step_index = self._pop_matching_tool_index(
            call_uid=row.tool_call_uid,
            call_id=row.tool_call_id,
        )
        if step_index is None:
            return

        existing = self._steps[step_index]
        duration_ms = (
            row.timestamp_ms - existing.timestamp_ms
            if existing.timestamp_ms > 0 and row.timestamp_ms >= existing.timestamp_ms
            else None
        )
        result = activity.truncate_utf8_text(row.content)
        error = (
            activity.normalize_error_message(row.tool_error)
            if row.tool_failed
            else None
        )
        self._steps[step_index] = dataclasses.replace(
            existing,
            status=(
                activity.StepStatus.FAILED
                if row.tool_failed
                else activity.StepStatus.COMPLETED
            ),
            duration_ms=duration_ms,
            result=result,
            error=error,
        )

    def _allocate_step_id(self, candidate: str) -> str:
        if candidate not in self._used_step_ids:
            self._used_step_ids.add(candidate)
            return candidate
        suffix = 2
        while f"{candidate}#{suffix}" in self._used_step_ids:
            suffix += 1
        unique = f"{candidate}#{suffix}"
        self._used_step_ids.add(unique)
        return unique

    def _pop_matching_tool_index(
        self,
        *,
        call_uid: str | None,
        call_id: str | None,
    ) -> int | None:
        if call_uid is not None and call_uid in self._pending_by_uid:
            step_index = self._pending_by_uid.pop(call_uid)
            if call_id is not None:
                self._discard_pending_call_id(call_id, step_index)
            return step_index
        if call_id is not None:
            queue = self._pending_by_call_id.get(call_id)
            if queue is not None and queue:
                return queue.popleft()
        return None

    def _discard_pending_call_id(self, call_id: str, step_index: int) -> None:
        queue = self._pending_by_call_id.get(call_id)
        if queue is None or not queue:
            return
        try:
            queue.remove(step_index)
        except ValueError:
            return


def project_visible_history(
    rows: Sequence[StoredTranscriptRow],
) -> tuple[HistoryMessage, ...]:
    logical_rows = _deduplicate_logical_rows(rows)
    projected: list[HistoryMessage] = []
    accumulator = _TurnStepAccumulator()

    for row in logical_rows:
        if row.role == _TOOL_ROLE:
            accumulator.apply_tool_result(row)
            continue

        chat_role = _parse_chat_role(row.role)
        if chat_role is None:
            continue

        if chat_role is chat_domain.MessageRole.USER:
            if not row.is_steering:
                accumulator.clear()
            projected.append(
                HistoryMessage(
                    message_id=row.message_id,
                    role=chat_role,
                    content=row.content,
                    timestamp_ms=row.timestamp_ms,
                    client_message_id=row.client_message_id,
                    is_steering=row.is_steering,
                    steps=accumulator.drain() if row.is_steering else (),
                    merged_client_message_ids=row.merged_client_message_ids,
                    steering_lines=row.steering_lines,
                ),
            )
            continue

        if row.has_tool_calls:
            _record_tool_turn_row(accumulator, row)
            continue

        if row.reasoning is not None and row.reasoning:
            accumulator.add_thought(
                step_id=f"row-{row.message_id}-reasoning",
                text=row.reasoning,
                timestamp_ms=row.timestamp_ms,
            )
        if not row.content:
            continue

        projected.append(
            HistoryMessage(
                message_id=row.message_id,
                role=chat_role,
                content=row.content,
                timestamp_ms=row.timestamp_ms,
                client_message_id=row.client_message_id,
                steps=accumulator.drain(),
            ),
        )

    return tuple(projected)


def _record_tool_turn_row(
    accumulator: _TurnStepAccumulator,
    row: _LogicalTranscriptRow,
) -> None:
    reasoning_text = row.reasoning.strip() if row.reasoning is not None else ""
    if reasoning_text:
        accumulator.add_thought(
            step_id=f"row-{row.message_id}-reasoning",
            text=reasoning_text,
            timestamp_ms=row.timestamp_ms,
        )
    interim_text = row.content.strip()
    if interim_text and interim_text != reasoning_text:
        accumulator.add_thought(
            step_id=f"row-{row.message_id}-interim",
            text=interim_text,
            timestamp_ms=row.timestamp_ms,
        )
    for index, tool_call in enumerate(row.tool_calls):
        accumulator.add_tool_call(
            row_id=row.message_id,
            index=index,
            tool_call=tool_call,
            timestamp_ms=row.timestamp_ms,
        )


def _deduplicate_logical_rows(
    rows: Sequence[StoredTranscriptRow],
) -> list[_LogicalTranscriptRow]:
    ordered_rows = sorted(
        (row for row in rows if row.row_id > 0),
        key=lambda item: (item.session_index, item.row_id),
    )
    client_ids: dict[str, str] = {}
    for row in ordered_rows:
        if (
            row.role == "user"
            and row.message_uid is not None
            and row.message_uid
            and row.platform_message_id is not None
            and row.platform_message_id
        ):
            client_ids[row.message_uid] = row.platform_message_id

    groups: dict[tuple[str, str | int], list[StoredTranscriptRow]] = {}
    for row in ordered_rows:
        identity = _row_identity(row, client_ids)
        groups.setdefault(identity, []).append(row)

    logical: list[_LogicalTranscriptRow] = []
    for group in groups.values():
        merged = _merge_logical_row(group)
        if merged is not None:
            logical.append(merged)

    logical.sort(key=lambda item: item.message_id)
    return logical


def _row_identity(
    row: StoredTranscriptRow, client_ids: dict[str, str]
) -> tuple[str, str | int]:
    uid = row.message_uid
    if row.role == "user":
        client_id = row.platform_message_id
        if client_id is None and uid is not None:
            client_id = client_ids.get(uid)
        if client_id is not None and client_id:
            return "client", client_id
    if uid is not None and uid:
        return "uid", uid
    return "row", row.row_id


def _merge_logical_row(
    group: Sequence[StoredTranscriptRow],
) -> _LogicalTranscriptRow | None:
    first_row = group[0]
    latest_row = group[-1]
    if latest_row.visibility is RowVisibility.REWOUND:
        return None
    if _is_non_display_row(latest_row):
        return None

    timestamp_ms = (
        first_row.timestamp_ms
        if first_row.timestamp_ms > 0
        else latest_row.timestamp_ms
    )
    client_message_id = _first_non_empty_text(
        row.platform_message_id for row in reversed(group)
    )
    reasoning = _first_non_empty_text(row.reasoning for row in reversed(group))
    tool_calls = _first_non_empty_tool_calls(row.tool_calls for row in reversed(group))
    has_tool_calls = any(row.has_tool_calls for row in group) or bool(tool_calls)
    tool_call_id = _first_non_empty_text(row.tool_call_id for row in reversed(group))
    tool_call_uid = _first_non_empty_text(row.tool_call_uid for row in reversed(group))
    tool_name = _first_non_empty_text(row.tool_name for row in reversed(group))
    tool_failed = any(row.tool_failed for row in group)
    tool_error = _first_non_empty_text(row.tool_error for row in reversed(group))

    return _LogicalTranscriptRow(
        message_id=first_row.row_id,
        role=latest_row.role,
        content=latest_row.content,
        timestamp_ms=timestamp_ms,
        client_message_id=client_message_id,
        merged_client_message_ids=latest_row.merged_client_message_ids,
        steering_lines=latest_row.steering_lines,
        is_steering=latest_row.display_kind == STEER_DISPLAY_KIND,
        has_tool_calls=has_tool_calls,
        reasoning=reasoning,
        tool_calls=tool_calls,
        tool_call_id=tool_call_id,
        tool_call_uid=tool_call_uid,
        tool_name=tool_name,
        tool_failed=tool_failed,
        tool_error=tool_error,
    )


def _first_non_empty_text(values: Iterable[str | None]) -> str | None:
    for value in values:
        if value is not None and value.strip():
            return value
    return None


def _first_non_empty_tool_calls(
    values: Iterable[tuple[activity.ToolCallRecord, ...]],
) -> tuple[activity.ToolCallRecord, ...]:
    for value in values:
        if value:
            return value
    return ()


def _is_non_display_row(row: StoredTranscriptRow) -> bool:
    if row.compressed_summary or row.model_only:
        return True
    return row.display_kind == _HIDDEN_DISPLAY_KIND


def _parse_chat_role(raw_role: str) -> chat_domain.MessageRole | None:
    if raw_role == chat_domain.MessageRole.USER.value:
        return chat_domain.MessageRole.USER
    if raw_role == chat_domain.MessageRole.ASSISTANT.value:
        return chat_domain.MessageRole.ASSISTANT
    return None


def _validate_history_request(request: HistoryRequest) -> _ValidatedHistoryRequest:
    conversation_id = chat_domain.validate_conversation_id(request.conversation_id)
    after_id = _validate_optional_cursor(
        request.after_id,
        field_name="after_id",
        minimum=0,
    )
    before_id = _validate_optional_cursor(
        request.before_id,
        field_name="before_id",
        minimum=1,
    )
    limit = _validate_limit(request.limit)
    fingerprint = _validate_fingerprint(request.fingerprint)

    if after_id is not None and before_id is not None:
        msg = "after_id and before_id cannot both be provided"
        raise chat_domain.InvalidChatParamsError(msg)
    if after_id is not None and fingerprint is not None:
        msg = "fingerprint cannot be used with after_id"
        raise chat_domain.InvalidChatParamsError(msg)

    return _ValidatedHistoryRequest(
        conversation_id=conversation_id,
        after_id=after_id,
        before_id=before_id,
        limit=limit,
        fingerprint=fingerprint,
    )


def _validate_optional_cursor(
    value: int | None,
    *,
    field_name: str,
    minimum: int,
) -> int | None:
    if value is None:
        return None
    if isinstance(value, bool) or value < minimum:
        msg = f"{field_name} must be an integer >= {minimum}"
        raise chat_domain.InvalidChatParamsError(msg)
    return value


def _validate_limit(value: int | None) -> int:
    if value is None:
        return DEFAULT_HISTORY_PAGE_SIZE
    if isinstance(value, bool) or value < 1 or value > MAX_HISTORY_PAGE_SIZE:
        msg = f"limit must be between 1 and {MAX_HISTORY_PAGE_SIZE}"
        raise chat_domain.InvalidChatParamsError(msg)
    return value


def _validate_fingerprint(value: str | None) -> str | None:
    if value is None:
        return None
    if not value or not value.strip():
        msg = "fingerprint must not be empty"
        raise chat_domain.InvalidChatParamsError(msg)
    if len(value) > MAX_FINGERPRINT_LENGTH:
        msg = f"fingerprint must be at most {MAX_FINGERPRINT_LENGTH} characters"
        raise chat_domain.InvalidChatParamsError(msg)
    if any(unicodedata.category(ch) == "Cc" for ch in value):
        msg = "fingerprint must not contain control characters"
        raise chat_domain.InvalidChatParamsError(msg)
    return value


class HistoryService:
    def __init__(self, *, store: HistoryStore) -> None:
        self._store = store

    async def get_history(self, request: HistoryRequest) -> HistoryPage:
        validated = _validate_history_request(request)
        all_messages = await self._store.read_conversation_history(
            validated.conversation_id,
        )
        if all_messages is None:
            msg = f"conversation {validated.conversation_id!r} not found"
            raise conversations.ConversationNotFoundError(msg)

        if validated.after_id is not None:
            return _slice_after_id(
                validated.conversation_id,
                all_messages,
                after_id=validated.after_id,
                limit=validated.limit,
            )

        return _slice_page(
            validated.conversation_id,
            all_messages,
            before_id=validated.before_id,
            limit=validated.limit,
            expected_fingerprint=validated.fingerprint,
        )


def _slice_after_id(
    conversation_id: str,
    all_messages: Sequence[HistoryMessage],
    *,
    after_id: int,
    limit: int,
) -> HistoryPage:
    newer = [msg for msg in all_messages if msg.message_id > after_id]
    page = tuple(newer[:limit])
    return HistoryPage(
        conversation_id=conversation_id,
        messages=page,
        has_more=len(newer) > limit,
        unchanged=False,
        fingerprint=compute_page_fingerprint(page),
    )


def _slice_page(
    conversation_id: str,
    all_messages: Sequence[HistoryMessage],
    *,
    before_id: int | None,
    limit: int,
    expected_fingerprint: str | None,
) -> HistoryPage:
    eligible = (
        [msg for msg in all_messages if msg.message_id < before_id]
        if before_id is not None
        else list(all_messages)
    )
    page = tuple(eligible[-limit:])
    has_more = len(eligible) > len(page)
    computed_fingerprint = compute_page_fingerprint(page)
    if (
        expected_fingerprint is not None
        and expected_fingerprint == computed_fingerprint
    ):
        return HistoryPage(
            conversation_id=conversation_id,
            messages=(),
            has_more=has_more,
            unchanged=True,
            fingerprint=computed_fingerprint,
        )
    return HistoryPage(
        conversation_id=conversation_id,
        messages=page,
        has_more=has_more,
        unchanged=False,
        fingerprint=computed_fingerprint,
    )
