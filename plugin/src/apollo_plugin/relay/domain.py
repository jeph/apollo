from __future__ import annotations

import asyncio
import contextlib
import dataclasses
import enum
import logging
import math
from collections.abc import Awaitable, Callable, Coroutine
from typing import TYPE_CHECKING, Protocol
from urllib import parse as urllib_parse

from apollo_plugin.push import domain as push_domain

if TYPE_CHECKING:
    import datetime as dt

DEFAULT_INITIAL_BACKOFF_SECONDS = 0.5
DEFAULT_MAX_BACKOFF_SECONDS = 30.0
DEFAULT_BACKOFF_MULTIPLIER = 2.0

_ALLOWED_WS_SCHEMES = frozenset({"ws", "wss"})
_LOGGER = logging.getLogger(__name__)


class RelayConfigError(ValueError):
    pass


class RelayTransportError(Exception):
    pass


class RelayConnectionReplacedError(RelayTransportError):
    pass


class RelayPasswordRejectedError(RelayTransportError):
    pass


class ConnectionState(enum.StrEnum):
    DISCONNECTED = "disconnected"
    CONNECTING = "connecting"
    CONNECTED = "connected"
    RECONNECTING = "reconnecting"


def normalize_relay_url(raw: str) -> str:
    url = raw.strip().rstrip("/")
    message = "Expected a ws:// or wss:// URL without credentials, query or fragment"
    try:
        parsed = urllib_parse.urlsplit(url)
        port = parsed.port
    except ValueError as error:
        raise RelayConfigError(message) from error
    if (
        parsed.scheme not in _ALLOWED_WS_SCHEMES
        or parsed.hostname is None
        or parsed.username is not None
        or port == 0
        or parsed.netloc.endswith(":")
        or any(char.isspace() or char in "?#\\" for char in url)
    ):
        raise RelayConfigError(message)
    return url


@dataclasses.dataclass(frozen=True)
class RelayLimits:
    max_data_sessions: int = 16
    max_pending_pushes: int = 4
    control_max_bytes: int = 16 * 1024
    ws_max_queue: int = 4
    ws_write_limit_bytes: int = 32 * 1024
    connect_timeout_seconds: float = 10.0
    proof_timeout_seconds: float = 5.0
    noise_handshake_timeout_seconds: float = 10.0
    push_timeout_seconds: float = 20.0
    write_timeout_seconds: float = 20.0
    close_timeout_seconds: float = 2.0
    ping_interval_seconds: float = 30.0
    read_timeout_seconds: float = 90.0

    def __post_init__(self) -> None:
        for name, value in vars(self).items():
            if not 0 < value < math.inf:
                msg = f"{name} must be finite and positive"
                raise RelayConfigError(msg)
        if self.ping_interval_seconds >= self.read_timeout_seconds:
            msg = "ping_interval_seconds must be less than read_timeout_seconds"
            raise RelayConfigError(msg)


DEFAULT_LIMITS = RelayLimits()


@dataclasses.dataclass(frozen=True)
class RelayConfig:
    relay_url: str
    initial_backoff_seconds: float = DEFAULT_INITIAL_BACKOFF_SECONDS
    max_backoff_seconds: float = DEFAULT_MAX_BACKOFF_SECONDS
    backoff_multiplier: float = DEFAULT_BACKOFF_MULTIPLIER
    limits: RelayLimits = DEFAULT_LIMITS
    relay_password: str | None = dataclasses.field(default=None, repr=False)

    allow_insecure_ws: dataclasses.InitVar[bool] = False

    def __post_init__(self, allow_insecure_ws: bool) -> None:
        url = normalize_relay_url(self.relay_url)
        if not allow_insecure_ws and urllib_parse.urlsplit(url).scheme != "wss":
            msg = "Relay connections require wss:// outside local development"
            raise RelayConfigError(msg)
        object.__setattr__(self, "relay_url", url)
        if self.initial_backoff_seconds <= 0:
            msg = "initial_backoff_seconds must be positive"
            raise RelayConfigError(msg)
        if self.max_backoff_seconds < self.initial_backoff_seconds:
            msg = "max_backoff_seconds must be >= initial_backoff_seconds"
            raise RelayConfigError(msg)
        if self.backoff_multiplier < 1.0:
            msg = "backoff_multiplier must be >= 1.0"
            raise RelayConfigError(msg)

    def backoff_delay_seconds(self, attempt: int) -> float:
        exponent = max(attempt - 1, 0)
        try:
            delay = self.initial_backoff_seconds * (self.backoff_multiplier**exponent)
        except OverflowError:
            return self.max_backoff_seconds
        return min(delay, self.max_backoff_seconds)


@dataclasses.dataclass(frozen=True)
class AppConnectSignal:
    session_id: str
    mailbox_id: str
    device_id: str | None = None
    challenge_id: str | None = None


class SessionAdmissionUnavailableError(Exception):
    pass


class SessionRejection(enum.StrEnum):
    UNAUTHORIZED = "unauthorized"
    BUSY = "busy"


@dataclasses.dataclass(frozen=True)
class RelayStatusSnapshot:
    state: ConnectionState
    relay_url: str
    mailbox_id: str
    active_sessions: int
    reconnect_attempts: int
    pid: int
    updated_at: dt.datetime
    connected_at: dt.datetime | None = None
    last_error: str | None = None


class ControlChannel(Protocol):
    async def recv_signal(self) -> AppConnectSignal | None: ...

    async def request_push(self, push: push_domain.Request) -> push_domain.Result: ...

    async def reject_session(
        self, session_id: str, rejection: SessionRejection
    ) -> None: ...

    async def close(self) -> None: ...


class DataChannel(Protocol):
    async def recv_bytes(self) -> bytes | None: ...

    async def send_bytes(self, payload: bytes) -> None: ...

    async def close(self) -> None: ...


class RelayTransport(Protocol):
    async def connect_control(self) -> ControlChannel: ...

    async def connect_data(self, session_id: str) -> DataChannel: ...


class StatusSink(Protocol):
    def write_status(self, snapshot: RelayStatusSnapshot) -> None: ...


class StatusReader(Protocol):
    def read_status(self) -> tuple[RelayStatusSnapshot | None, bool]: ...


DataSession = Callable[[DataChannel], Coroutine[None, None, None]]
SessionAdmission = Callable[[AppConnectSignal], DataSession | None]


@dataclasses.dataclass(frozen=True)
class RelayRuntime:
    status_sink: StatusSink
    clock: Callable[[], dt.datetime]
    sleep: Callable[[float], Awaitable[None]]
    pid: int
    on_connected: Callable[[], None] | None = None


async def drain_data_session(data_channel: DataChannel) -> None:
    while await data_channel.recv_bytes() is not None:
        pass


class RelayClient:
    def __init__(
        self,
        config: RelayConfig,
        mailbox_id: str,
        transport: RelayTransport,
        admit_session: SessionAdmission,
        runtime: RelayRuntime,
    ) -> None:
        self._config = config
        self._mailbox_id = mailbox_id
        self._transport = transport
        self._admit_session = admit_session
        self._runtime = runtime

        self._connected_event = asyncio.Event()
        self._control_task: asyncio.Task[None] | None = None
        self._active_control: ControlChannel | None = None
        self._session_tasks: dict[str, asyncio.Task[None]] = {}
        self._active_sessions: set[str] = set()

        self._state = ConnectionState.DISCONNECTED
        self._reconnect_attempts = 0
        self._connected_at: dt.datetime | None = None
        self._last_error: str | None = None

    def status(self) -> RelayStatusSnapshot:
        return RelayStatusSnapshot(
            state=self._state,
            relay_url=self._config.relay_url,
            mailbox_id=self._mailbox_id,
            active_sessions=len(self._active_sessions),
            reconnect_attempts=self._reconnect_attempts,
            pid=self._runtime.pid,
            updated_at=self._runtime.clock(),
            connected_at=self._connected_at,
            last_error=self._last_error,
        )

    def active_session_ids(self) -> frozenset[str]:
        return frozenset(self._active_sessions)

    def start(self) -> None:
        if self._control_task is not None and not self._control_task.done():
            return
        self._connected_event.clear()
        self._control_task = asyncio.create_task(
            self._control_loop(),
            name="apollo-relay-control",
        )

    async def wait_connected(self, wait_seconds: float) -> bool:
        try:
            await asyncio.wait_for(self._connected_event.wait(), timeout=wait_seconds)
        except TimeoutError:
            return False
        return True

    async def send_push(self, push: push_domain.Push) -> push_domain.Delivery:
        result = await self._request_push(push)
        if isinstance(result, push_domain.Delivery):
            return result
        return push_domain.Delivery.FAILED

    async def begin_push(self, push: push_domain.BeginPush) -> bool | None:
        result = await self._request_push(push)
        return result if isinstance(result, bool) else None

    async def confirm_push(self, push: push_domain.ConfirmPush) -> str | None:
        result = await self._request_push(push)
        return result.value if isinstance(result, push_domain.Grant) else None

    async def _request_push(self, push: push_domain.Request) -> push_domain.Result:
        control = self._active_control
        if control is None:
            return push_domain.Delivery.FAILED
        try:
            async with asyncio.timeout(self._config.limits.push_timeout_seconds):
                return await control.request_push(push)
        except (RelayTransportError, OSError):
            return push_domain.Delivery.FAILED

    async def stop(self) -> None:
        self._connected_event.clear()
        self._active_control = None
        tasks = list(self._session_tasks.values())
        if self._control_task is not None:
            tasks.append(self._control_task)
        for task in tasks:
            task.cancel()
        if tasks:
            await asyncio.gather(*tasks, return_exceptions=True)
        self._control_task = None
        self._session_tasks.clear()
        self._active_sessions.clear()

        self._connected_at = None
        self._publish_state(ConnectionState.DISCONNECTED, last_error=None)

    async def _control_loop(self) -> None:
        while True:
            next_state = (
                ConnectionState.RECONNECTING
                if self._reconnect_attempts > 0
                else ConnectionState.CONNECTING
            )
            self._publish_state(next_state, last_error=self._last_error)

            error_message = await self._run_single_control_connection()
            self._connected_at = None
            self._reconnect_attempts += 1
            self._publish_state(
                ConnectionState.RECONNECTING,
                last_error=error_message,
            )

            delay = self._config.backoff_delay_seconds(self._reconnect_attempts)
            await self._runtime.sleep(delay)

    async def _run_single_control_connection(self) -> str:
        try:
            control = await self._transport.connect_control()
        except (RelayTransportError, OSError) as exc:
            _LOGGER.warning(
                "failed to connect relay control channel: %s", type(exc).__name__
            )
            return type(exc).__name__

        self._active_control = control
        self._reconnect_attempts = 0
        self._connected_at = self._runtime.clock()
        self._publish_state(ConnectionState.CONNECTED, last_error=None)
        self._connected_event.set()
        _LOGGER.info("connected relay control channel")
        if self._runtime.on_connected is not None:
            self._runtime.on_connected()

        try:
            return await self._read_control_signals(control)
        finally:
            self._active_control = None
            self._connected_event.clear()
            await self._close(control)

    async def _read_control_signals(self, control: ControlChannel) -> str:
        try:
            while (signal := await control.recv_signal()) is not None:
                await self._handle_connect_signal(control, signal)
        except RelayConnectionReplacedError:
            _LOGGER.warning("relay control connection replaced by newer plugin")
            return "relay control connection replaced"
        except (RelayTransportError, OSError) as exc:
            return type(exc).__name__
        return "relay control channel closed"

    async def _handle_connect_signal(
        self, control: ControlChannel, signal: AppConnectSignal
    ) -> None:
        if signal.mailbox_id != self._mailbox_id:
            _LOGGER.warning("ignoring app_connect for mismatched mailbox")
            return
        if signal.session_id in self._session_tasks:
            return
        if len(self._session_tasks) >= self._config.limits.max_data_sessions:
            await control.reject_session(signal.session_id, SessionRejection.BUSY)
            return
        task = asyncio.create_task(
            self._run_data_session(control, signal),
            name="apollo-relay-data",
        )
        self._session_tasks[signal.session_id] = task

    async def _run_data_session(
        self, control: ControlChannel, signal: AppConnectSignal
    ) -> None:
        data_channel: DataChannel | None = None
        try:
            try:
                session = self._admit_session(signal)
            except SessionAdmissionUnavailableError:
                await control.reject_session(signal.session_id, SessionRejection.BUSY)
                return
            if session is None:
                await control.reject_session(
                    signal.session_id, SessionRejection.UNAUTHORIZED
                )
                return
            data_channel = await self._transport.connect_data(signal.session_id)
            self._active_sessions.add(signal.session_id)
            self._publish_snapshot()
            await session(data_channel)
        except (RelayTransportError, OSError) as exc:
            _LOGGER.debug(
                "data session ended with transport error: %s", type(exc).__name__
            )
        finally:
            self._active_sessions.discard(signal.session_id)
            if data_channel is not None:
                await self._close(data_channel)
            self._session_tasks.pop(signal.session_id, None)
            self._publish_snapshot()

    async def _close(self, channel: DataChannel | ControlChannel) -> None:
        with contextlib.suppress(RelayTransportError, OSError):
            async with asyncio.timeout(self._config.limits.close_timeout_seconds):
                await channel.close()

    def _publish_state(
        self,
        state: ConnectionState,
        *,
        last_error: str | None,
    ) -> None:
        self._state = state
        self._last_error = last_error
        self._publish_snapshot()

    def _publish_snapshot(self) -> None:
        self._runtime.status_sink.write_status(self.status())
