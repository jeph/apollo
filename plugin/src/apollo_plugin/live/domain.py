from __future__ import annotations

import dataclasses
from typing import Protocol

from apollo_plugin.chat import domain as chat_domain

MAX_SDP_LENGTH = 64 * 1024
MAX_PROVIDER_MESSAGE_LENGTH = 300
MAX_QUESTION_LENGTH = 2000
MAX_LOOK_TEXT_BYTES = 900
VOICE_PATTERN = "^[A-Za-z0-9_-]{1,64}$"


@dataclasses.dataclass(frozen=True)
class Offer:
    conversation_id: str
    sdp: str = dataclasses.field(repr=False)
    voice: str | None = None


@dataclasses.dataclass(frozen=True)
class Call:
    call_id: str
    answer_sdp: str = dataclasses.field(repr=False)


@dataclasses.dataclass(frozen=True)
class Look:
    jpeg: bytes = dataclasses.field(repr=False)
    question: str | None = dataclasses.field(default=None, repr=False)


@dataclasses.dataclass(frozen=True)
class Status:
    # None when Hermes can't tell.
    is_signed_in: bool | None
    voices: tuple[str, ...]
    default_voice: str


class LiveError(Exception):
    pass


class NotSignedInError(LiveError):
    pass


class UsedUpError(LiveError):
    def __init__(self, *, resets_at_ms: int, message: str | None = None) -> None:
        super().__init__("the voice allowance is used up")
        self.resets_at_ms = resets_at_ms
        self.message = None if message is None else _shortened(message)


class RefusedError(LiveError):
    def __init__(self, message: str) -> None:
        super().__init__("the voice provider refused the call")
        self.message = _shortened(message)


class UnavailableError(LiveError):
    pass


class TooSlowError(LiveError):
    pass


class CallStarter(Protocol):
    async def start(self, offer: Offer) -> Call: ...

    async def status(self) -> Status: ...


class ScreenReader(Protocol):
    async def describe(self, jpeg: bytes) -> str | None: ...

    async def answer(self, question: str, jpeg: bytes) -> str | None: ...


class LiveService:
    def __init__(
        self, calls: CallStarter | None, screens: ScreenReader | None = None
    ) -> None:
        self._calls = calls
        self._screens = screens

    @property
    def can_start(self) -> bool:
        return self._calls is not None

    async def start(self, offer: Offer) -> Call:
        chat_domain.validate_conversation_id(offer.conversation_id)
        if self._calls is None:
            raise UnavailableError
        return await self._calls.start(offer)

    async def look(self, look: Look) -> str | None:
        if self._screens is None:
            raise UnavailableError
        if look.question is None:
            return await self._screens.describe(look.jpeg)
        return await self._screens.answer(look.question, look.jpeg)

    async def status(self) -> Status:
        if self._calls is None:
            raise UnavailableError
        return await self._calls.status()


def _shortened(message: str) -> str:
    return message.strip()[:MAX_PROVIDER_MESSAGE_LENGTH]
