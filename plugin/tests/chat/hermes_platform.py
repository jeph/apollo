from __future__ import annotations

import dataclasses
import enum


class Platform(enum.StrEnum):
    APOLLO = "apollo"


class MessageType(enum.StrEnum):
    TEXT = "text"
    COMMAND = "command"
    DOCUMENT = "document"


class Outcome(enum.StrEnum):
    SUCCESS = "success"
    FAILURE = "failure"
    CANCELLED = "cancelled"


@dataclasses.dataclass
class SendResult:
    success: bool
    message_id: str | None = None
    error: str | None = None
