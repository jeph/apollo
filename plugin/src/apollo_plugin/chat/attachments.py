from __future__ import annotations

import dataclasses
import re
import unicodedata
from typing import Protocol

CHUNK_BYTES = 256 * 1024
MAX_BYTES = 128 * 1024 * 1024
MAX_COUNT = 25
MAX_NAME_BYTES = 255
MAX_MIME_LENGTH = 255
MIME_PATTERN = r"^[A-Za-z0-9!#$&^_.+-]+/[A-Za-z0-9!#$&^_.+-]+$"


@dataclasses.dataclass(frozen=True)
class Attachment:
    id: str
    name: str
    mime_type: str
    size_bytes: int
    inline_image: bool = False


@dataclasses.dataclass(frozen=True)
class Upload:
    name: str
    mime_type: str
    data: bytes = dataclasses.field(repr=False)
    inline_image: bool = False


@dataclasses.dataclass(frozen=True)
class Chunk:
    data: bytes = dataclasses.field(repr=False)
    file_sha256: str | None = None


@dataclasses.dataclass(frozen=True)
class Message:
    text: str
    attachments: tuple[Attachment, ...]


class Store(Protocol):
    async def append(
        self,
        conversation_id: str,
        key: str | None,
        text: str,
        uploads: tuple[Upload, ...],
    ) -> Message: ...

    def lookup(self, conversation_id: str, key: str) -> Message | None: ...

    async def read(self, attachment_id: str, offset: int) -> Chunk | None: ...

    def delete(self, conversation_id: str, key: str | None = None) -> None: ...


def user_key(client_message_id: str) -> str:
    return f"user:{client_message_id}"


def assistant_key(first_attachment_id: str) -> str:
    return f"assistant:{first_attachment_id}"


def screen_key(request_id: str) -> str:
    return f"screen:{request_id}"


def fits_message(
    uploads: tuple[Upload, ...], existing: tuple[Attachment, ...] = ()
) -> bool:
    return (
        len(uploads) + len(existing) <= MAX_COUNT
        and sum(len(item.data) for item in uploads)
        + sum(item.size_bytes for item in existing)
        <= MAX_BYTES
        and all(
            item.data and is_safe_name(item.name) and is_valid_mime_type(item.mime_type)
            for item in uploads
        )
    )


def is_safe_name(name: str) -> bool:
    return (
        bool(name)
        and name == name.strip()
        and not name.startswith(".")
        and not name.endswith(".")
        and not any(
            char in "/\\:" or unicodedata.category(char) == "Cc" for char in name
        )
        and len(name.encode()) <= MAX_NAME_BYTES
    )


def is_valid_mime_type(mime_type: str) -> bool:
    return (
        len(mime_type) <= MAX_MIME_LENGTH
        and re.fullmatch(MIME_PATTERN, mime_type) is not None
    )
