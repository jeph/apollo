from __future__ import annotations

import asyncio
import dataclasses
import enum
import logging
from typing import TYPE_CHECKING, Protocol, TypeAlias

from apollo_plugin.chat import attachments as media
from apollo_plugin.chat import domain as chat_domain

if TYPE_CHECKING:
    from collections.abc import Callable

LOOK_TIMEOUT_SECONDS = 15.0
MAX_JPEG_BYTES = 1024 * 1024
_JPEG_MAGIC = b"\xff\xd8\xff"
_PICTURE_NAME = "Screenshot.jpg"
_PICTURE_MIME_TYPE = "image/jpeg"

_LOGGER = logging.getLogger(__name__)


class FailureReason(enum.StrEnum):
    CLOSED = "closed"
    DENIED = "denied"
    BLOCKED = "blocked"
    FAILED = "failed"
    UNAVAILABLE = "unavailable"
    TIMED_OUT = "timed_out"


@dataclasses.dataclass(frozen=True)
class Capture:
    app: str | None
    jpeg: bytes = dataclasses.field(repr=False)


@dataclasses.dataclass(frozen=True)
class Picture:
    app: str | None
    attachment_id: str
    jpeg: bytes = dataclasses.field(repr=False)


@dataclasses.dataclass(frozen=True)
class Failure:
    reason: FailureReason


Answer: TypeAlias = Capture | Failure
Look: TypeAlias = Picture | Failure


class ScreenRequester(Protocol):
    def request(self, request_id: str, conversation_id: str) -> object | None: ...


@dataclasses.dataclass(frozen=True)
class _PendingLook:
    session: object
    answer: asyncio.Future[Answer]


def is_jpeg(data: bytes) -> bool:
    return data.startswith(_JPEG_MAGIC)


class ScreenService:
    def __init__(
        self,
        *,
        requester: ScreenRequester,
        attachments: media.Store,
        next_id: Callable[[], str],
        timeout_seconds: float = LOOK_TIMEOUT_SECONDS,
    ) -> None:
        self._requester = requester
        self._attachments = attachments
        self._next_id = next_id
        self._timeout_seconds = timeout_seconds
        self._pending: dict[str, _PendingLook] = {}

    async def look(self, conversation_id: str) -> Look:
        request_id = self._next_id()
        session = self._requester.request(request_id, conversation_id)
        if session is None:
            return Failure(FailureReason.UNAVAILABLE)
        answer = await self._wait_for_answer(request_id, session)
        if isinstance(answer, Failure):
            return answer
        return await self._store(conversation_id, request_id, answer)

    def share(self, session: object, request_id: str, answer: Answer) -> bool:
        pending = self._pending.get(request_id)
        if pending is None or pending.session is not session or pending.answer.done():
            return False
        pending.answer.set_result(answer)
        return True

    def withdraw(self, session: object) -> None:
        self._end(session, FailureReason.CLOSED)

    def disconnect(self, session: object) -> None:
        self._end(session, FailureReason.UNAVAILABLE)

    def _end(self, session: object, reason: FailureReason) -> None:
        for request_id in self._pending:
            self.share(session, request_id, Failure(reason))

    async def _wait_for_answer(self, request_id: str, session: object) -> Answer:
        answer = asyncio.Future[Answer]()
        self._pending[request_id] = _PendingLook(session, answer)
        try:
            async with asyncio.timeout(self._timeout_seconds):
                return await answer
        except TimeoutError:
            return Failure(FailureReason.TIMED_OUT)
        finally:
            del self._pending[request_id]

    async def _store(
        self, conversation_id: str, request_id: str, capture: Capture
    ) -> Look:
        upload = media.Upload(_PICTURE_NAME, _PICTURE_MIME_TYPE, capture.jpeg)
        try:
            saved = await self._attachments.append(
                conversation_id, media.screen_key(request_id), "", (upload,)
            )
        except chat_domain.GatewayUnavailableError as exc:
            _LOGGER.warning("failed to store a screen picture: %s", exc)
            return Failure(FailureReason.FAILED)
        return Picture(capture.app, saved.attachments[0].id, capture.jpeg)
