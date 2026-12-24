from __future__ import annotations

import dataclasses
import enum
import logging
from typing import TYPE_CHECKING, Protocol, TypeAlias

from apollo_plugin.chat import attachments as media
from apollo_plugin.chat import domain as chat_domain
from apollo_plugin.shared import session_requests

if TYPE_CHECKING:
    from collections.abc import Callable

LOOK_TIMEOUT_SECONDS = 15.0
MAX_JPEG_BYTES = 1024 * 1024
MAX_ELEMENTS_LENGTH = 24_000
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
    jpeg: bytes | None = dataclasses.field(default=None, repr=False)
    elements: str | None = dataclasses.field(default=None, repr=False)


@dataclasses.dataclass(frozen=True)
class Picture:
    app: str | None
    attachment_id: str
    jpeg: bytes = dataclasses.field(repr=False)
    elements: str | None = dataclasses.field(default=None, repr=False)
    can_control_phone: bool = False


@dataclasses.dataclass(frozen=True)
class ElementList:
    app: str | None
    elements: str = dataclasses.field(repr=False)


@dataclasses.dataclass(frozen=True)
class Failure:
    reason: FailureReason


Answer: TypeAlias = Capture | Failure
Look: TypeAlias = Picture | ElementList | Failure


@dataclasses.dataclass(frozen=True)
class AskedPhone:
    session: object
    can_control_phone: bool


class ScreenRequester(Protocol):
    def request(
        self, request_id: str, conversation_id: str, *, picture: bool
    ) -> AskedPhone | None: ...


class ScreenService:
    def __init__(
        self,
        *,
        requester: ScreenRequester,
        queue: session_requests.RequestQueue,
        attachments: media.Store,
        next_id: Callable[[], str],
        timeout_seconds: float = LOOK_TIMEOUT_SECONDS,
    ) -> None:
        self._requester = requester
        self._queue = queue
        self._attachments = attachments
        self._next_id = next_id
        self._requests = session_requests.SessionRequests[Answer](timeout_seconds)

    async def look(self, conversation_id: str, *, picture: bool = True) -> Look:
        request_id = self._next_id()
        async with self._queue.turn(conversation_id):
            phone = self._requester.request(
                request_id, conversation_id, picture=picture
            )
            if phone is None:
                return Failure(FailureReason.UNAVAILABLE)
            answer = await self._requests.wait(
                request_id, phone.session, timed_out=Failure(FailureReason.TIMED_OUT)
            )
        if isinstance(answer, Failure):
            return answer
        if answer.jpeg is None:
            return (
                ElementList(answer.app, answer.elements)
                if answer.elements is not None
                else Failure(FailureReason.FAILED)
            )
        attachment_id = await self._store(conversation_id, request_id, answer.jpeg)
        if attachment_id is None:
            return Failure(FailureReason.FAILED)
        return Picture(
            app=answer.app,
            attachment_id=attachment_id,
            jpeg=answer.jpeg,
            elements=answer.elements,
            can_control_phone=phone.can_control_phone,
        )

    def share(self, session: object, request_id: str, answer: Answer) -> bool:
        return self._requests.answer(session, request_id, answer)

    def withdraw(self, session: object) -> None:
        self._requests.end(session, Failure(FailureReason.CLOSED))

    def disconnect(self, session: object) -> None:
        self._requests.end(session, Failure(FailureReason.UNAVAILABLE))

    async def _store(
        self, conversation_id: str, request_id: str, jpeg: bytes
    ) -> str | None:
        upload = media.Upload(_PICTURE_NAME, _PICTURE_MIME_TYPE, jpeg)
        try:
            saved = await self._attachments.append(
                conversation_id, media.screen_key(request_id), "", (upload,)
            )
        except chat_domain.GatewayUnavailableError as exc:
            _LOGGER.warning("failed to store a screen picture: %s", exc)
            return None
        return saved.attachments[0].id
