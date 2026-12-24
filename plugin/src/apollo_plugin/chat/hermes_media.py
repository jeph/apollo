from __future__ import annotations

import asyncio
import importlib
import mimetypes
import os
import pathlib
import re
import stat
from typing import TYPE_CHECKING
from urllib import parse as urlparse

from apollo_plugin.chat import attachments
from apollo_plugin.chat import domain as chat_domain

if TYPE_CHECKING:
    import contextlib
    from collections.abc import Callable


def is_voice_message(
    uploads: tuple[attachments.Upload | attachments.Attachment, ...], text: str
) -> bool:
    return (
        not text.strip()
        and len(uploads) == 1
        and uploads[0].mime_type == "audio/mp4"
        and re.fullmatch(r"voice-[0-9]+\.m4a", uploads[0].name) is not None
    )


_MARKER = "MEDIA:"
_PATH_PREFIXES = ("/", "~", "./", "../", "file://")
_DIRECTIVE = re.compile(
    rf"(?<!\w){_MARKER}[ \t]*[\"'`]?"
    rf"(?:{'|'.join(map(re.escape, _PATH_PREFIXES))})[^\r\n]*"
)


def without_media_directives(content: str) -> str:
    if _MARKER not in content:
        return content
    return _DIRECTIVE.sub("", content).strip() or "Attachment unavailable"


class MediaDeltaFilter:
    def __init__(self) -> None:
        self._tail = ""
        self._previous = ""
        self._in_path = False

    def __call__(self, delta: str) -> str:
        if self._in_path:
            boundary = re.search(r"[\r\n]", delta)
            if boundary is None:
                return ""
            delta = delta[boundary.start() :]
            self._in_path = False
        text = self._previous + self._tail + delta
        offset = len(self._previous)
        self._tail = ""
        if _MARKER in text:
            text = _DIRECTIVE.sub(self._hide_path, text)
        start = text.rfind(_MARKER[0], offset)
        if start >= 0 and (start == 0 or not re.match(r"\w", text[start - 1])):
            candidate = text[start:]
            if _is_partial_directive(candidate):
                self._tail = candidate
                text = text[:start]
        self._previous = "x" if re.match(r"\w", text[-1:]) else " "
        return text[offset:]

    def _hide_path(self, match: re.Match[str]) -> str:
        self._in_path = match.end() == len(match.string)
        return ""


def _is_partial_directive(text: str) -> bool:
    if _MARKER.startswith(text):
        return True
    if not text.startswith(_MARKER):
        return False
    path = text[len(_MARKER) :].lstrip(" \t")
    if path.startswith(('"', "'", "`")):
        path = path[1:]
    return any(prefix.startswith(path) for prefix in _PATH_PREFIXES)


async def inbound(
    uploads: tuple[attachments.Upload, ...],
    text: str,
    cleanup: contextlib.ExitStack,
) -> dict[str, object]:
    if not uploads:
        return {}
    base = importlib.import_module("gateway.platforms.base")
    event = importlib.import_module("gateway.platforms.event")
    paths: list[str] = []
    types: list[str] = []
    for upload in uploads:
        extension = pathlib.Path(upload.name).suffix.lower()
        filename = (
            f"upload{extension}"
            if re.fullmatch(r"\.[a-z0-9]{1,16}", extension)
            else "upload"
        )
        try:
            cached = await base.cache_media_bytes_async(
                upload.data, filename=filename, mime_type=upload.mime_type
            )
        except OSError as exc:
            raise chat_domain.GatewayUnavailableError from exc
        except ValueError as exc:
            msg = "Invalid media"
            raise chat_domain.InvalidChatParamsError(msg) from exc
        if cached is None:
            msg = "Invalid image"
            raise chat_domain.InvalidChatParamsError(msg)
        cleanup.callback(pathlib.Path(cached.path).unlink, missing_ok=True)
        paths.append(cached.path)
        types.append(cached.media_type)
    message_type = event.MessageType.DOCUMENT
    if is_voice_message(uploads, text):
        message_type = event.MessageType.VOICE
    elif all(mime.startswith("image/") for mime in types):
        message_type = event.MessageType.PHOTO
    return {
        "message_type": message_type,
        "media_urls": paths,
        "media_types": types,
        "media_filenames": [upload.name for upload in uploads],
    }


def _is_inside(path: pathlib.Path, directory: pathlib.Path) -> bool:
    return directory.exists() and any(
        parent.samefile(directory) for parent in path.parents
    )


def read_delivery(
    path: str,
    name: str | None,
    *,
    validate_path: Callable[[str], str | None],
    private_dir: pathlib.Path,
) -> attachments.Upload:
    safe = validate_path(path)
    if safe is None or _is_inside(pathlib.Path(safe), private_dir):
        msg = "Attachment cannot be delivered"
        raise ValueError(msg)
    filename = name or pathlib.Path(safe).name
    if not attachments.is_safe_name(filename):
        msg = "Invalid attachment name"
        raise ValueError(msg)
    flags = os.O_RDONLY | getattr(os, "O_NOFOLLOW", 0) | getattr(os, "O_NONBLOCK", 0)
    with os.fdopen(os.open(safe, flags), "rb") as handle:
        info = os.fstat(handle.fileno())
        if (
            not stat.S_ISREG(info.st_mode)
            or info.st_nlink != 1
            or not 0 < info.st_size <= attachments.MAX_BYTES
        ):
            msg = "Invalid attachment file or size"
            raise ValueError(msg)
        data = handle.read(info.st_size + 1)
        if len(data) != info.st_size:
            msg = "Attachment changed while reading"
            raise ValueError(msg)
    mime = (
        mimetypes.guess_type(filename)[0]
        or mimetypes.guess_type(safe)[0]
        or "application/octet-stream"
    )
    return attachments.Upload(filename, mime, data)


async def outbound(
    path: str, name: str | None, private_dir: pathlib.Path
) -> attachments.Upload:
    base = importlib.import_module("gateway.platforms.base")
    remote = path.startswith(("https://", "http://"))
    if remote:
        suffix = pathlib.Path(urlparse.urlsplit(path).path).suffix.lower()
        extension = (
            suffix if suffix in {".png", ".webp", ".gif", ".jpeg", ".jpg"} else ".jpg"
        )
        path = str(await base.cache_image_from_url(path, ext=extension))
    try:
        return await asyncio.to_thread(
            read_delivery,
            path,
            name,
            validate_path=base.validate_media_delivery_path,
            private_dir=private_dir,
        )
    finally:
        if remote:
            await asyncio.to_thread(pathlib.Path(path).unlink, missing_ok=True)
