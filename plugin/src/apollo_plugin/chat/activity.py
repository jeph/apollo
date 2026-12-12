from __future__ import annotations

import dataclasses
import enum
import json
from collections.abc import Mapping

MAX_STEP_TEXT_BYTES = 64 * 1024
MAX_ERROR_MESSAGE_LENGTH = 512
TRUNCATION_SUFFIX = "…"


class StepKind(enum.StrEnum):
    THOUGHT = "thought"
    TOOL = "tool"


class StepStatus(enum.StrEnum):
    RUNNING = "running"
    COMPLETED = "completed"
    FAILED = "failed"


@dataclasses.dataclass(frozen=True)
class ActivityStep:
    step_id: str
    kind: StepKind
    status: StepStatus
    timestamp_ms: int
    duration_ms: int | None = None
    text: str | None = None
    tool_name: str | None = None
    arguments: str | None = None
    result: str | None = None
    error: str | None = None


@dataclasses.dataclass(frozen=True)
class StepEvent:
    conversation_id: str
    step: ActivityStep


@dataclasses.dataclass(frozen=True)
class ToolCallRecord:
    tool_name: str
    call_id: str | None = None
    call_uid: str | None = None
    arguments: str | None = None


@dataclasses.dataclass(frozen=True)
class ToolStartInput:
    tool_name: str
    tool_call_id: str | None = None
    arguments: str | None = None
    turn_id: str | None = None


@dataclasses.dataclass(frozen=True)
class ToolFinishInput:
    tool_name: str
    tool_call_id: str | None = None
    arguments: str | None = None
    result: str | None = None
    duration_ms: int | None = None
    failed: bool = False
    error: str | None = None
    turn_id: str | None = None


def normalize_error_message(raw: str | None) -> str | None:
    if raw is None:
        return None
    collapsed = " ".join(raw.split())
    if not collapsed:
        return None
    if len(collapsed) <= MAX_ERROR_MESSAGE_LENGTH:
        return collapsed
    return f"{collapsed[: MAX_ERROR_MESSAGE_LENGTH - 1].rstrip()}{TRUNCATION_SUFFIX}"


def truncate_utf8_text(
    value: str,
    max_bytes: int = MAX_STEP_TEXT_BYTES,
) -> str:
    encoded = value.encode("utf-8")
    if len(encoded) <= max_bytes:
        return value
    suffix_bytes = TRUNCATION_SUFFIX.encode("utf-8")
    if max_bytes <= len(suffix_bytes):
        return encoded[:max_bytes].decode("utf-8", errors="ignore")
    budget = max_bytes - len(suffix_bytes)
    prefix = encoded[:budget].decode("utf-8", errors="ignore")
    return f"{prefix}{TRUNCATION_SUFFIX}"


def serialize_tool_payload(
    raw: object,
    *,
    max_bytes: int = MAX_STEP_TEXT_BYTES,
) -> str | None:
    if raw is None:
        return None
    if isinstance(raw, str):
        return truncate_utf8_text(raw, max_bytes=max_bytes)
    if isinstance(raw, (Mapping, list, tuple, bool, int, float)):
        try:
            rendered = json.dumps(raw, ensure_ascii=False, sort_keys=True)
        except (TypeError, ValueError):
            rendered = str(raw)
        return truncate_utf8_text(rendered, max_bytes=max_bytes)
    return truncate_utf8_text(str(raw), max_bytes=max_bytes)
