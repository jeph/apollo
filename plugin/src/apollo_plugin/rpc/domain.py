from __future__ import annotations

import dataclasses
import unicodedata
from typing import TYPE_CHECKING, Protocol

if TYPE_CHECKING:
    from collections.abc import Mapping

PROTOCOL_VERSION = 1
MIN_SUPPORTED_PROTOCOL_VERSION = 1
MAX_SUPPORTED_PROTOCOL_VERSION = 1
MAX_DEVICE_NAME_LENGTH = 128

METHOD_HELLO = "hello"
METHOD_PAIR = "pair"
METHOD_SEND = "send"
METHOD_STOP = "stop"

EVENT_TURN = "turn"
EVENT_MESSAGE = "message"
EVENT_DELTA = "delta"


@dataclasses.dataclass(frozen=True)
class HelloRequest:
    protocol_version: int


@dataclasses.dataclass(frozen=True)
class HelloResponse:
    protocol_version: int
    plugin_version: str
    min_protocol_version: int
    max_protocol_version: int


@dataclasses.dataclass(frozen=True)
class PairRequest:
    device_name: str


@dataclasses.dataclass(frozen=True)
class PairResponse:
    device_id: str
    device_secret: str
    preview_key: str


@dataclasses.dataclass(frozen=True)
class SendRequest:
    conversation_id: str
    client_message_id: str
    text: str


@dataclasses.dataclass(frozen=True)
class SendResponse:
    conversation_id: str
    client_message_id: str
    deduplicated: bool


@dataclasses.dataclass(frozen=True)
class StopRequest:
    conversation_id: str


@dataclasses.dataclass(frozen=True)
class StopResponse:
    conversation_id: str
    stopped: bool


@dataclasses.dataclass(frozen=True)
class AuthenticatedDevice:
    device_id: str
    device_name: str


@dataclasses.dataclass(frozen=True)
class RpcSessionContext:
    authenticated_device: AuthenticatedDevice | None = None
    pair_handler: PairHandler | None = None


class RpcDomainError(Exception):
    def __init__(self, details: str) -> None:
        super().__init__(details)
        self.details = details


class UnsupportedProtocolVersionError(RpcDomainError):
    def __init__(
        self,
        *,
        requested_version: int,
        min_version: int,
        max_version: int,
    ) -> None:
        details = (
            f"protocol version {requested_version} is not supported; "
            f"supported range is {min_version}..{max_version}"
        )
        super().__init__(details)
        self.requested_version = requested_version
        self.min_version = min_version
        self.max_version = max_version


class PairingUnavailableError(RpcDomainError):
    def __init__(
        self,
        details: str = "pairing is not active on this gateway",
    ) -> None:
        super().__init__(details)


class UnauthorizedError(RpcDomainError):
    def __init__(
        self,
        details: str = "paired device authentication is required for this call",
    ) -> None:
        super().__init__(details)


class GatewayUnavailableError(RpcDomainError):
    pass


class InvalidParamsError(RpcDomainError):
    @classmethod
    def empty_device_name(cls) -> InvalidParamsError:
        return cls("device_name must not be empty")

    @classmethod
    def device_name_too_long(cls, max_length: int) -> InvalidParamsError:
        return cls(f"device_name must be at most {max_length} characters")

    @classmethod
    def device_name_control_chars(cls) -> InvalidParamsError:
        return cls("device_name must not contain control characters")


class EncryptedMessageChannel(Protocol):
    async def send_message(self, payload: bytes) -> None: ...

    async def recv_message(self) -> bytes | None: ...

    async def close(self) -> None: ...


class PairHandler(Protocol):
    async def handle_pair(self, request: PairRequest) -> PairResponse: ...


class SendHandler(Protocol):
    async def handle_send(self, request: SendRequest) -> SendResponse: ...


class StopHandler(Protocol):
    async def handle_stop(self, request: StopRequest) -> StopResponse: ...


@dataclasses.dataclass(frozen=True)
class ActivePairingChallenge:
    psk: bytes
    pair_handler: PairHandler


class PairingChallengeProvider(Protocol):
    def active_challenge(self) -> ActivePairingChallenge | None: ...


class EventSender(Protocol):
    async def send_event(
        self,
        method: str,
        params: Mapping[str, object],
    ) -> None: ...


class SessionEventObserver(Protocol):
    async def register(self, sender: EventSender) -> None: ...

    def unregister(self, sender: EventSender) -> None: ...


class RpcSessionServer(Protocol):
    async def serve_channel(self, channel: EncryptedMessageChannel) -> None: ...


@dataclasses.dataclass(frozen=True)
class RpcHandlers:
    pair_handler: PairHandler | None = None
    send_handler: SendHandler | None = None
    stop_handler: StopHandler | None = None


class CoreRpcService:
    def __init__(
        self,
        *,
        plugin_version: str,
        min_protocol_version: int = MIN_SUPPORTED_PROTOCOL_VERSION,
        max_protocol_version: int = MAX_SUPPORTED_PROTOCOL_VERSION,
        handlers: RpcHandlers | None = None,
    ) -> None:
        if min_protocol_version < 1 or max_protocol_version < min_protocol_version:
            msg = (
                "invalid supported protocol version range: "
                f"{min_protocol_version}..{max_protocol_version}"
            )
            raise ValueError(msg)
        resolved = handlers if handlers is not None else RpcHandlers()
        self._plugin_version = plugin_version
        self._min_protocol_version = min_protocol_version
        self._max_protocol_version = max_protocol_version
        self._pair_handler = resolved.pair_handler
        self._send_handler = resolved.send_handler
        self._stop_handler = resolved.stop_handler

    def handle_hello(self, request: HelloRequest) -> HelloResponse:
        if (
            request.protocol_version < self._min_protocol_version
            or request.protocol_version > self._max_protocol_version
        ):
            raise UnsupportedProtocolVersionError(
                requested_version=request.protocol_version,
                min_version=self._min_protocol_version,
                max_version=self._max_protocol_version,
            )
        return HelloResponse(
            protocol_version=request.protocol_version,
            plugin_version=self._plugin_version,
            min_protocol_version=self._min_protocol_version,
            max_protocol_version=self._max_protocol_version,
        )

    async def handle_pair(self, request: PairRequest) -> PairResponse:
        device_name = _normalize_device_name(request.device_name)
        if self._pair_handler is None:
            raise PairingUnavailableError
        return await self._pair_handler.handle_pair(
            PairRequest(device_name=device_name),
        )

    async def handle_send(self, request: SendRequest) -> SendResponse:
        if self._send_handler is None:
            raise UnauthorizedError
        return await self._send_handler.handle_send(request)

    async def handle_stop(self, request: StopRequest) -> StopResponse:
        if self._stop_handler is None:
            raise UnauthorizedError
        return await self._stop_handler.handle_stop(request)


def _normalize_device_name(raw_name: str) -> str:
    trimmed = raw_name.strip()
    if not trimmed:
        raise InvalidParamsError.empty_device_name()
    if len(trimmed) > MAX_DEVICE_NAME_LENGTH:
        raise InvalidParamsError.device_name_too_long(MAX_DEVICE_NAME_LENGTH)
    if any(unicodedata.category(ch) == "Cc" for ch in trimmed):
        raise InvalidParamsError.device_name_control_chars()
    return trimmed
