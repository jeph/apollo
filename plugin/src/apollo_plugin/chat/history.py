from __future__ import annotations

import dataclasses
import enum
import hashlib
import unicodedata
from typing import TYPE_CHECKING, Protocol

from apollo_plugin.chat import conversations
from apollo_plugin.chat import domain as chat_domain

if TYPE_CHECKING:
    from collections.abc import Sequence

DEFAULT_HISTORY_PAGE_SIZE = 50
MAX_HISTORY_PAGE_SIZE = 200
MAX_FINGERPRINT_LENGTH = 128
FINGERPRINT_VERSION = "v1"

_HIDDEN_DISPLAY_KIND = "hidden"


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
    model_only: bool = False
    has_tool_calls: bool = False


@dataclasses.dataclass(frozen=True)
class HistoryMessage:
    message_id: int
    role: chat_domain.MessageRole
    content: str
    timestamp_ms: int
    client_message_id: str | None = None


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
        hasher.update(b"\n")
    return f"{FINGERPRINT_VERSION}:{hasher.hexdigest()}"


def project_visible_history(
    rows: Sequence[StoredTranscriptRow],
) -> tuple[HistoryMessage, ...]:
    ordered_rows = sorted(
        rows,
        key=lambda item: (item.session_index, item.row_id),
    )
    groups: dict[tuple[str, str | int], list[StoredTranscriptRow]] = {}
    for row in ordered_rows:
        if row.row_id <= 0:
            continue
        identity: tuple[str, str | int] = (
            ("uid", row.message_uid)
            if row.message_uid is not None and bool(row.message_uid)
            else ("row", row.row_id)
        )
        groups.setdefault(identity, []).append(row)

    projected: list[HistoryMessage] = []
    for group in groups.values():
        message = _project_logical_message(group)
        if message is not None:
            projected.append(message)

    projected.sort(key=lambda item: item.message_id)
    return tuple(projected)


def _project_logical_message(
    group: Sequence[StoredTranscriptRow],
) -> HistoryMessage | None:
    first_row = group[0]
    latest_row = group[-1]
    if latest_row.visibility is RowVisibility.REWOUND:
        return None
    if _is_non_display_row(latest_row):
        return None

    role = _parse_chat_role(latest_row.role)
    if role is None:
        return None
    if role is chat_domain.MessageRole.ASSISTANT and (
        latest_row.has_tool_calls or not latest_row.content
    ):
        return None

    timestamp_ms = (
        first_row.timestamp_ms
        if first_row.timestamp_ms > 0
        else latest_row.timestamp_ms
    )
    client_message_id = latest_row.platform_message_id or first_row.platform_message_id
    return HistoryMessage(
        message_id=first_row.row_id,
        role=role,
        content=latest_row.content,
        timestamp_ms=timestamp_ms,
        client_message_id=client_message_id,
    )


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
