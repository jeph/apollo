from __future__ import annotations

import asyncio
import contextlib
import dataclasses
import enum
import logging
from collections.abc import Awaitable, Callable
from typing import TYPE_CHECKING, Protocol
from urllib import parse as urllib_parse

from apollo_plugin.push import domain as push_domain

if TYPE_CHECKING:
    import datetime as dt

DEFAULT_INITIAL_BACKOFF_SECONDS = 0.5
DEFAULT_MAX_BACKOFF_SECONDS = 30.0
DEFAULT_BACKOFF_MULTIPLIER = 2.0
DEFAULT_CONNECT_TIMEOUT_SECONDS = 10.0
DEFAULT_PUSH_TIMEOUT_SECONDS = 20.0
_PUSH_CONCURRENCY = 4

_ALLOWED_WS_SCHEMES = frozenset({"ws", "wss"})
_LOGGER = logging.getLogger(__name__)


class RelayConfigError(ValueError):
    pass


class RelayTransportError(Exception):
    pass


class RelayConnectionReplacedError(RelayTransportError):
    pass


class ConnectionState(enum.StrEnum):
    DISCONNECTED = "disconnected"
    CONNECTING = "connecting"
    CONNECTED = "connected"
    RECONNECTING = "reconnecting"


def _normalize_relay_url(raw: str) -> str:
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
class RelayConfig:
    relay_url: str
    initial_backoff_seconds: float = DEFAULT_INITIAL_BACKOFF_SECONDS
    max_backoff_seconds: float = DEFAULT_MAX_BACKOFF_SECONDS
    backoff_multiplier: float = DEFAULT_BACKOFF_MULTIPLIER
    connect_timeout_seconds: float = DEFAULT_CONNECT_TIMEOUT_SECONDS
    push_timeout_seconds: float = DEFAULT_PUSH_TIMEOUT_SECONDS

    def __post_init__(self) -> None:
        object.__setattr__(self, "relay_url", _normalize_relay_url(self.relay_url))
        if self.initial_backoff_seconds <= 0:
            msg = "initial_backoff_seconds must be positive"
            raise RelayConfigError(msg)
        if self.max_backoff_seconds < self.initial_backoff_seconds:
            msg = "max_backoff_seconds must be >= initial_backoff_seconds"
            raise RelayConfigError(msg)
        if self.backoff_multiplier < 1.0:
            msg = "backoff_multiplier must be >= 1.0"
            raise RelayConfigError(msg)
        if self.connect_timeout_seconds <= 0:
            msg = "connect_timeout_seconds must be positive"
            raise RelayConfigError(msg)
        if self.push_timeout_seconds <= 0:
            msg = "push_timeout_seconds must be positive"
            raise RelayConfigError(msg)

    def backoff_delay_seconds(self, attempt: int) -> float:
        exponent = max(attempt - 1, 0)
        delay = self.initial_backoff_seconds * (self.backoff_multiplier**exponent)
        return min(delay, self.max_backoff_seconds)


@dataclasses.dataclass(frozen=True)
class AppConnectSignal:
    session_id: str
    mailbox_id: str
    device_id: str | None = None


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

    async def send_push(self, push: push_domain.Push) -> push_domain.Delivery: ...

    async def close(self) -> None: ...


class DataChannel(Protocol):
    async def recv_bytes(self) -> bytes | None: ...

    async def send_bytes(self, payload: bytes) -> None: ...

    async def close(self) -> None: ...


class RelayTransport(Protocol):
    async def connect_control(
        self,
        relay_url: str,
        mailbox_id: str,
    ) -> ControlChannel: ...

    async def connect_data(
        self,
        relay_url: str,
        mailbox_id: str,
        session_id: str,
    ) -> DataChannel: ...


class StatusSink(Protocol):
    def write_status(self, snapshot: RelayStatusSnapshot) -> None: ...


class StatusReader(Protocol):
    def read_status(self) -> tuple[RelayStatusSnapshot | None, bool]: ...


DataSessionHandler = Callable[[AppConnectSignal, DataChannel], Awaitable[None]]


@dataclasses.dataclass(frozen=True)
class RelayRuntime:
    status_sink: StatusSink
    clock: Callable[[], dt.datetime]
    sleep: Callable[[float], Awaitable[None]]
    pid: int


async def drain_data_session(
    signal: AppConnectSignal,
    data_channel: DataChannel,
) -> None:
    _LOGGER.debug(
        "holding data session open mailbox_id=%s session_id=%s",
        signal.mailbox_id,
        signal.session_id,
    )
    while await data_channel.recv_bytes() is not None:
        pass


class RelayClient:
    def __init__(
        self,
        config: RelayConfig,
        mailbox_id: str,
        transport: RelayTransport,
        session_handler: DataSessionHandler,
        runtime: RelayRuntime,
    ) -> None:
        self._config = config
        self._mailbox_id = mailbox_id
        self._transport = transport
        self._session_handler = session_handler
        self._runtime = runtime

        self._stop_event = asyncio.Event()
        self._connected_event = asyncio.Event()
        self._control_task: asyncio.Task[None] | None = None
        self._active_control: ControlChannel | None = None
        self._push_slots = asyncio.Semaphore(_PUSH_CONCURRENCY)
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
        self._stop_event.clear()
        self._connected_event.clear()
        self._control_task = asyncio.create_task(
            self._control_loop(),
            name=f"apollo-relay-control-{self._mailbox_id}",
        )

    async def wait_connected(self, wait_seconds: float) -> bool:
        try:
            await asyncio.wait_for(self._connected_event.wait(), timeout=wait_seconds)
        except TimeoutError:
            return False
        return True

    async def send_push(self, push: push_domain.Push) -> push_domain.Delivery:
        async with self._push_slots:
            control = self._active_control
            if control is None:
                return push_domain.Delivery.FAILED
            try:
                async with asyncio.timeout(self._config.push_timeout_seconds):
                    return await control.send_push(push)
            except (RelayTransportError, OSError):
                return push_domain.Delivery.FAILED

    async def stop(self) -> None:
        self._stop_event.set()
        self._connected_event.clear()

        active_control = self._active_control
        self._active_control = None
        if active_control is not None:
            with contextlib.suppress(RelayTransportError, OSError):
                await active_control.close()

        if self._control_task is not None:
            self._control_task.cancel()
            with contextlib.suppress(asyncio.CancelledError):
                await self._control_task
            self._control_task = None

        pending_sessions = list(self._session_tasks.values())
        for task in pending_sessions:
            task.cancel()
        if pending_sessions:
            await asyncio.gather(*pending_sessions, return_exceptions=True)
        self._session_tasks.clear()
        self._active_sessions.clear()

        self._connected_at = None
        self._publish_state(ConnectionState.DISCONNECTED, last_error=None)

    async def _control_loop(self) -> None:
        while not self._stop_event.is_set():
            next_state = (
                ConnectionState.RECONNECTING
                if self._reconnect_attempts > 0
                else ConnectionState.CONNECTING
            )
            self._publish_state(next_state, last_error=self._last_error)

            error_message = await self._run_single_control_connection()
            if self._stop_event.is_set():
                return

            self._connected_event.clear()
            self._connected_at = None
            self._reconnect_attempts += 1
            self._publish_state(
                ConnectionState.RECONNECTING,
                last_error=error_message,
            )

            delay = self._config.backoff_delay_seconds(self._reconnect_attempts)
            await self._sleep_unless_stopped(delay)

    async def _run_single_control_connection(self) -> str:
        try:
            control = await self._transport.connect_control(
                self._config.relay_url,
                self._mailbox_id,
            )
        except (RelayTransportError, OSError) as exc:
            _LOGGER.warning("failed to connect relay control channel: %s", exc)
            return str(exc)

        self._active_control = control
        self._reconnect_attempts = 0
        self._connected_at = self._runtime.clock()
        self._publish_state(ConnectionState.CONNECTED, last_error=None)
        self._connected_event.set()
        _LOGGER.info(
            "connected relay control channel relay_url=%s mailbox_id=%s",
            self._config.relay_url,
            self._mailbox_id,
        )

        try:
            return await self._read_control_signals(control)
        finally:
            if self._active_control is control:
                self._active_control = None
            with contextlib.suppress(RelayTransportError, OSError):
                await control.close()

    async def _read_control_signals(self, control: ControlChannel) -> str:
        while not self._stop_event.is_set():
            try:
                signal = await control.recv_signal()
            except RelayConnectionReplacedError as exc:
                _LOGGER.warning("relay control connection replaced by newer plugin")
                return str(exc)
            except (RelayTransportError, OSError) as exc:
                return str(exc)

            if signal is None:
                return "relay control channel closed"

            self._handle_connect_signal(signal)
        return "client stopped"

    def _handle_connect_signal(self, signal: AppConnectSignal) -> None:
        if signal.mailbox_id != self._mailbox_id:
            _LOGGER.warning(
                "ignoring app_connect for mismatched mailbox_id=%s expected=%s",
                signal.mailbox_id,
                self._mailbox_id,
            )
            return
        self._spawn_data_session(signal)

    def _spawn_data_session(self, signal: AppConnectSignal) -> None:
        if signal.session_id in self._session_tasks:
            return
        task = asyncio.create_task(
            self._run_data_session(signal),
            name=f"apollo-relay-data-{signal.session_id}",
        )
        self._session_tasks[signal.session_id] = task

    async def _run_data_session(self, signal: AppConnectSignal) -> None:
        data_channel: DataChannel | None = None
        try:
            data_channel = await self._transport.connect_data(
                self._config.relay_url,
                signal.mailbox_id,
                signal.session_id,
            )
            self._active_sessions.add(signal.session_id)
            self._publish_snapshot()
            await self._session_handler(signal, data_channel)
        except (RelayTransportError, OSError) as exc:
            _LOGGER.debug(
                "data session ended with transport error session_id=%s error=%s",
                signal.session_id,
                exc,
            )
        finally:
            self._active_sessions.discard(signal.session_id)
            self._session_tasks.pop(signal.session_id, None)
            if data_channel is not None:
                with contextlib.suppress(RelayTransportError, OSError):
                    await data_channel.close()
            self._publish_snapshot()

    async def _sleep_unless_stopped(self, delay_seconds: float) -> None:
        async def _wait_delay() -> None:
            await self._runtime.sleep(delay_seconds)

        sleep_task = asyncio.create_task(_wait_delay())
        stop_task = asyncio.create_task(self._stop_event.wait())
        _, pending = await asyncio.wait(
            {sleep_task, stop_task},
            return_when=asyncio.FIRST_COMPLETED,
        )
        for task in pending:
            task.cancel()
            with contextlib.suppress(asyncio.CancelledError):
                await task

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
