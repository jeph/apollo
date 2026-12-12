from __future__ import annotations

import dataclasses
import enum

MAX_TOKEN_BYTES = 4096


class Kind(enum.StrEnum):
    REPLY = "reply"
    WAITING = "waiting"
    INBOX = "inbox"
    FAILURE = "failure"
    QUESTION_TIMEOUT = "question_timeout"
    APPROVAL_TIMEOUT = "approval_timeout"


class Delivery(enum.StrEnum):
    SENT = "sent"
    UNREGISTERED = "dead_token"
    FAILED = "failed"


@dataclasses.dataclass(frozen=True)
class Push:
    token: str = dataclasses.field(repr=False)
    conversation_id: str
    kind: Kind
    preview: str | None = dataclasses.field(repr=False)
