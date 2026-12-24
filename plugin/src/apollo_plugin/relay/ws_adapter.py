from __future__ import annotations

import asyncio
import http
import itertools
import logging
import re

import noise.connection
import websockets.asyncio.client
import websockets.exceptions

from apollo_plugin.credentials import domain as credentials_domain
from apollo_plugin.noise import domain as noise_domain
from apollo_plugin.noise import noiseprotocol_adapter
from apollo_plugin.push import domain as push_domain
from apollo_plugin.relay import control_rpc, domain
from apollo_plugin.shared import base64url

_PROOF_PROTOCOL = b"Noise_NK_25519_ChaChaPoly_SHA256"
_CHALLENGE_SIZE = credentials_domain.KEY_BYTE_LENGTH + noise_domain.NOISE_AEAD_TAG_BYTES
_POLICY_VIOLATION = 1008
_RELAY_ACCESS_HEADER = "Apollo-Relay-Password"

CLOSE_CODE_NORMAL = 1000
CLOSE_CODE_GOING_AWAY = 1001
CLOSE_CODE_PLUGIN_REPLACED = 4409
CLOSE_CODE_SESSION_NOT_FOUND = 4410

_CLEAN_CLOSE_CODES = frozenset({CLOSE_CODE_NORMAL, CLOSE_CODE_GOING_AWAY})
_LOGGER = logging.getLogger(__name__)
_SOCKET_LOGGER = logging.getLogger(f"{__name__}.socket")
_SOCKET_LOGGER.setLevel(logging.INFO)


def _password_headers(password: str | None) -> dict[str, str]:
    if password is None:
        return {}
    return {_RELAY_ACCESS_HEADER: base64url.encode_nopad(password.encode())}


async def _write(
    connection: websockets.asyncio.client.ClientConnection,
    payload: bytes | str,
    limits: domain.RelayLimits,
) -> None:
    try:
        async with asyncio.timeout(limits.write_timeout_seconds):
            await connection.send(payload)
    except asyncio.CancelledError:
        connection.transport.abort()
        raise
    except (OSError, websockets.exceptions.WebSocketException) as exc:
        connection.transport.abort()
        msg = f"relay write failed ({type(exc).__name__})"
        raise domain.RelayTransportError(msg) from exc


async def _close(
    connection: websockets.asyncio.client.ClientConnection,
    limits: domain.RelayLimits,
    code: int = CLOSE_CODE_NORMAL,
) -> None:
    try:
        async with asyncio.timeout(limits.close_timeout_seconds):
            await connection.close(code=code)
    except asyncio.CancelledError:
        connection.transport.abort()
        raise
    except (OSError, websockets.exceptions.WebSocketException):
        connection.transport.abort()


class WebsocketsControlConnection:
    def __init__(
        self,
        connection: websockets.asyncio.client.ClientConnection,
        limits: domain.RelayLimits,
    ) -> None:
        self._connection = connection
        self._limits = limits
        self._request_ids = itertools.count(1)
        self._pending: dict[int, asyncio.Future[push_domain.Result]] = {}

    async def request_push(self, push: push_domain.Request) -> push_domain.Result:
        if len(self._pending) >= self._limits.max_pending_pushes:
            return push_domain.Delivery.FAILED
        request_id = next(self._request_ids)
        reply = asyncio.Future[push_domain.Result]()
        self._pending[request_id] = reply
        try:
            await _write(
                self._connection,
                control_rpc.encode_push(request_id, push),
                self._limits,
            )
            return await reply
        finally:
            self._pending.pop(request_id, None)

    async def reject_session(
        self, session_id: str, rejection: domain.SessionRejection
    ) -> None:
        await _write(
            self._connection,
            control_rpc.encode_reject(session_id, rejection),
            self._limits,
        )

    async def recv_signal(self) -> domain.AppConnectSignal | None:
        while (raw_text := await self._recv_text()) is not None:
            try:
                message = control_rpc.parse_control_message(raw_text)
            except control_rpc.ControlProtocolError as exc:
                _LOGGER.warning("ignoring invalid relay control message: %s", exc)
                continue
            if isinstance(message, domain.AppConnectSignal):
                return message
            if message is None:
                continue
            reply = self._pending.get(message.request_id)
            if reply is not None and not reply.done():
                reply.set_result(message.result)
        return None

    async def _recv_text(self) -> str | None:
        try:
            message = await self._connection.recv()
        except websockets.exceptions.ConnectionClosed as exc:
            code = exc.rcvd.code if exc.rcvd is not None else None
            if code in _CLEAN_CLOSE_CODES:
                return None
            msg = f"websocket closed with code {code}"
            if code == CLOSE_CODE_PLUGIN_REPLACED:
                raise domain.RelayConnectionReplacedError(msg) from exc
            raise domain.RelayTransportError(msg) from exc
        except websockets.exceptions.WebSocketException as exc:
            raise domain.RelayTransportError(type(exc).__name__) from exc

        if not isinstance(message, str):
            msg = "expected text frame on relay control websocket"
            raise domain.RelayTransportError(msg)
        return message

    async def close(self) -> None:
        for reply in self._pending.values():
            if not reply.done():
                reply.set_result(push_domain.Delivery.FAILED)
        self._pending.clear()
        await _close(self._connection, self._limits)


class WebsocketsDataConnection:
    def __init__(
        self,
        connection: websockets.asyncio.client.ClientConnection,
        limits: domain.RelayLimits,
    ) -> None:
        self._connection = connection
        self._limits = limits

    async def recv_bytes(self) -> bytes | None:
        try:
            message = await self._connection.recv()
        except websockets.exceptions.ConnectionClosed:
            return None
        except websockets.exceptions.WebSocketException as exc:
            raise domain.RelayTransportError(type(exc).__name__) from exc

        if not isinstance(message, bytes):
            msg = "expected binary frame on relay data websocket"
            raise domain.RelayTransportError(msg)
        return message

    async def send_bytes(self, payload: bytes) -> None:
        await _write(self._connection, payload, self._limits)

    async def close(self) -> None:
        await _close(self._connection, self._limits)


class WebsocketsRelayTransport:
    def __init__(
        self, config: domain.RelayConfig, keypair: credentials_domain.KeyPair
    ) -> None:
        self._config = config
        self._limits = config.limits
        self._keypair = keypair

    async def connect_control(self) -> WebsocketsControlConnection:
        connection = await self._open("control", b"", self._limits.control_max_bytes)
        return WebsocketsControlConnection(connection, self._limits)

    async def connect_data(self, session_id: str) -> WebsocketsDataConnection:
        if not re.fullmatch(r"[A-Za-z0-9_-]{1,128}", session_id):
            msg = "invalid relay session identifier"
            raise domain.RelayTransportError(msg)
        connection = await self._open(
            "data", session_id.encode("ascii"), noise_domain.NOISE_MAX_MESSAGE_BYTES
        )
        return WebsocketsDataConnection(connection, self._limits)

    async def _open(
        self, channel: str, payload: bytes, max_size: int
    ) -> websockets.asyncio.client.ClientConnection:
        try:
            connection = await websockets.asyncio.client.connect(
                f"{self._config.relay_url}/v2/plugin/{channel}",
                additional_headers=_password_headers(self._config.relay_password),
                logger=_SOCKET_LOGGER,
                compression=None,
                max_size=max_size,
                max_queue=self._limits.ws_max_queue,
                write_limit=self._limits.ws_write_limit_bytes,
                open_timeout=self._limits.connect_timeout_seconds,
                close_timeout=self._limits.close_timeout_seconds,
                ping_interval=self._limits.ping_interval_seconds,
                ping_timeout=(
                    self._limits.read_timeout_seconds
                    - self._limits.ping_interval_seconds
                ),
            )
        except (websockets.exceptions.WebSocketException, OSError) as exc:
            if (
                isinstance(exc, websockets.exceptions.InvalidStatus)
                and exc.response.status_code == http.HTTPStatus.UNAUTHORIZED
            ):
                msg = "relay refused the password"
                raise domain.RelayPasswordRejectedError(msg) from exc
            msg = f"relay connection failed ({type(exc).__name__})"
            raise domain.RelayTransportError(msg) from exc

        try:
            async with asyncio.timeout(self._limits.proof_timeout_seconds):
                await self._prove(connection, channel, payload)
        except asyncio.CancelledError:
            await _close(connection, self._limits)
            raise
        except (
            websockets.exceptions.WebSocketException,
            OSError,
            noise_domain.NoiseSessionError,
            domain.RelayTransportError,
        ) as exc:
            await _close(connection, self._limits, _POLICY_VIOLATION)
            msg = f"relay proof failed ({type(exc).__name__})"
            raise domain.RelayTransportError(msg) from exc
        return connection

    async def _prove(
        self,
        connection: websockets.asyncio.client.ClientConnection,
        channel: str,
        payload: bytes,
    ) -> None:
        await _write(connection, self._keypair.public_key, self._limits)
        challenge = await connection.recv()
        if not isinstance(challenge, bytes) or len(challenge) != _CHALLENGE_SIZE:
            msg = "invalid relay challenge"
            raise domain.RelayTransportError(msg)

        responder = noise.connection.NoiseConnection.from_name(_PROOF_PROTOCOL)
        responder.set_as_responder()
        responder.set_keypair_from_private_bytes(
            noise.connection.Keypair.STATIC, self._keypair.private_key
        )
        responder.set_prologue(f"apollo-relay-v2:{channel}".encode("ascii"))
        responder.start_handshake()
        proof = noiseprotocol_adapter.NoiseProtocolCipherState(responder)
        if proof.read_handshake_message(challenge):
            msg = "unexpected relay challenge payload"
            raise domain.RelayTransportError(msg)
        await _write(connection, proof.write_handshake_message(payload), self._limits)
        if await connection.recv() != "ok":
            msg = "expected relay proof acknowledgment"
            raise domain.RelayTransportError(msg)
