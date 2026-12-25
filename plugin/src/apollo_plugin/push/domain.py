from __future__ import annotations

import dataclasses
import enum
from typing import TypeAlias

MAX_GRANT_BYTES = 256


class Kind(enum.StrEnum):
    REPLY = "reply"
    READ = "read"
    WAITING = "waiting"
    INBOX = "inbox"
    FAILURE = "failure"
    QUESTION_TIMEOUT = "question_timeout"
    APPROVAL_TIMEOUT = "approval_timeout"


class Delivery(enum.StrEnum):
    SENT = "sent"
    UNREGISTERED = "unregistered"
    FAILED = "failed"


@dataclasses.dataclass(frozen=True)
class Approval:
    prompt_id: str
    approve_label: str
    deny_label: str


@dataclasses.dataclass(frozen=True)
class Preview:
    title: str
    body: str
    approval: Approval | None = None


@dataclasses.dataclass(frozen=True)
class Push:
    device_id: str = dataclasses.field(repr=False)
    grant: str = dataclasses.field(repr=False)
    conversation_id: str
    kind: Kind
    preview: str | None = dataclasses.field(repr=False)
    message_id: int | None = None


@dataclasses.dataclass(frozen=True)
class _Authorization:
    device_id: str = dataclasses.field(repr=False)
    fid: str = dataclasses.field(repr=False)
    request_id: str = dataclasses.field(repr=False)


@dataclasses.dataclass(frozen=True)
class BeginPush(_Authorization):
    grant: str | None = dataclasses.field(repr=False)


@dataclasses.dataclass(frozen=True)
class ConfirmPush(_Authorization):
    challenge: str = dataclasses.field(repr=False)


@dataclasses.dataclass(frozen=True)
class Grant:
    value: str = dataclasses.field(repr=False)


Request: TypeAlias = Push | BeginPush | ConfirmPush
Result: TypeAlias = Delivery | bool | Grant
