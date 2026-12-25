from __future__ import annotations

import dataclasses
import hashlib
import unicodedata
from typing import TYPE_CHECKING, Protocol

from apollo_plugin.chat import activity, conversations, talk
from apollo_plugin.chat import attachments as media
from apollo_plugin.chat import domain as chat_domain

if TYPE_CHECKING:
    from collections.abc import Sequence

DEFAULT_HISTORY_PAGE_SIZE = 50
MAX_HISTORY_PAGE_SIZE = 200
MAX_FINGERPRINT_LENGTH = 128
FINGERPRINT_VERSION = "v2"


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
    spoken_lines: tuple[talk.SpokenLine, ...] = ()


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
        *,
        after_id: int | None = None,
        before_id: int | None = None,
        limit: int | None = None,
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
        for line in message.spoken_lines:
            hasher.update(
                f"spoken:{line.speaker.value}:{int(line.is_request)}:".encode("ascii")
            )
            _update_length_prefixed(hasher, line.text)
            hasher.update(b"\n")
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
    if value < minimum:
        msg = f"{field_name} must be an integer >= {minimum}"
        raise chat_domain.InvalidChatParamsError(msg)
    return value


def _validate_limit(value: int | None) -> int:
    if value is None:
        return DEFAULT_HISTORY_PAGE_SIZE
    if value < 1 or value > MAX_HISTORY_PAGE_SIZE:
        msg = f"limit must be between 1 and {MAX_HISTORY_PAGE_SIZE}"
        raise chat_domain.InvalidChatParamsError(msg)
    return value


def _validate_fingerprint(value: str | None) -> str | None:
    if value is None:
        return None
    if not value.strip():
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
        messages = await self._store.read_conversation_history(
            validated.conversation_id,
            after_id=validated.after_id,
            before_id=validated.before_id,
            limit=validated.limit + 1,
        )
        if messages is None:
            msg = f"conversation {validated.conversation_id!r} not found"
            raise conversations.ConversationNotFoundError(msg)

        has_more = len(messages) > validated.limit
        if has_more:
            messages = messages[:-1] if validated.after_id is not None else messages[1:]
        fingerprint = compute_page_fingerprint(messages)
        unchanged = validated.fingerprint == fingerprint
        return HistoryPage(
            conversation_id=validated.conversation_id,
            messages=() if unchanged else messages,
            has_more=has_more,
            unchanged=unchanged,
            fingerprint=fingerprint,
        )
