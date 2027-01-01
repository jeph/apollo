from __future__ import annotations

import dataclasses
import enum
from typing import TYPE_CHECKING, Protocol

from apollo_plugin.live import earlier_chat

if TYPE_CHECKING:
    from apollo_plugin.live import call_context

MAX_SDP_LENGTH = 64 * 1024
MAX_PROVIDER_MESSAGE_LENGTH = 300
MAX_TOLD_TEXT_LENGTH = 5000
MAX_SAID_LINES = 50
MAX_SAID_LINE_LENGTH = 4000
MAX_LOCALITY_LENGTH = 64
MIN_PICTURE_LENGTH = 64
MAX_PICTURE_LENGTH = 8191
MAX_AGENT_NAME_LENGTH = 32
AGENT_NAME_PATTERN = r"^\S+( \S+)*$"
DEFAULT_AGENT_NAME = "Apollo"
VOICE_PATTERN = "^[A-Za-z0-9_-]{1,64}$"


@dataclasses.dataclass(frozen=True)
class Offer:
    sdp: str = dataclasses.field(repr=False)
    language: str
    voice: str | None = None
    time_zone: str | None = None
    agent_name: str = DEFAULT_AGENT_NAME
    earlier: earlier_chat.EarlierChat = earlier_chat.NO_CHAT


class PilotPlatform(enum.StrEnum):
    ANDROID = "android"
    MACOS = "macos"
    WINDOWS = "windows"


@dataclasses.dataclass(frozen=True)
class PilotOffer:
    sdp: str = dataclasses.field(repr=False)
    platform: PilotPlatform
    width: int
    height: int
    language: str
    agent_name: str
    time_zone: str | None = None
    earlier: earlier_chat.EarlierChat = earlier_chat.NO_CHAT


@dataclasses.dataclass(frozen=True)
class Call:
    call_id: str
    answer_sdp: str = dataclasses.field(repr=False)


@dataclasses.dataclass(frozen=True)
class Status:
    # None when Hermes can't tell.
    is_signed_in: bool | None
    voices: tuple[str, ...]
    default_voice: str


@dataclasses.dataclass(frozen=True)
class SaidLine:
    speaker: call_context.Speaker
    text: str = dataclasses.field(repr=False)
    is_cut_off: bool = False


@dataclasses.dataclass(frozen=True)
class Telling:
    text: str = dataclasses.field(repr=False)
    said: tuple[SaidLine, ...]
    is_summary: bool = False


class LiveError(Exception):
    pass


class NotSignedInError(LiveError):
    pass


class UsedUpError(LiveError):
    def __init__(self, *, resets_at_ms: int) -> None:
        super().__init__("the voice allowance is used up")
        self.resets_at_ms = resets_at_ms


class RefusedError(LiveError):
    def __init__(self, message: str) -> None:
        super().__init__("the voice provider refused the call")
        self.message = message.strip()[:MAX_PROVIDER_MESSAGE_LENGTH]


class UnavailableError(LiveError):
    pass


class TooSlowError(LiveError):
    pass


class CallStarter(Protocol):
    async def start(self, offer: Offer) -> Call: ...

    async def status(self) -> Status: ...


class PilotStarter(Protocol):
    async def start(self, offer: PilotOffer) -> Call: ...


class TellingJudge(Protocol):
    async def was_told(self, telling: Telling) -> bool: ...


class LiveService:
    def __init__(
        self,
        calls: CallStarter | None,
        judge: TellingJudge | None = None,
        pilot: PilotStarter | None = None,
    ) -> None:
        self._calls = calls
        self._judge = judge
        self._pilot = pilot

    async def start(self, offer: Offer) -> Call:
        if self._calls is None:
            raise UnavailableError
        return await self._calls.start(offer)

    async def start_pilot(self, offer: PilotOffer) -> Call:
        if self._pilot is None:
            raise UnavailableError
        return await self._pilot.start(offer)

    async def status(self) -> Status:
        if self._calls is None:
            raise UnavailableError
        return await self._calls.status()

    async def was_told(self, telling: Telling) -> bool:
        if self._judge is None:
            raise UnavailableError
        return await self._judge.was_told(telling)
