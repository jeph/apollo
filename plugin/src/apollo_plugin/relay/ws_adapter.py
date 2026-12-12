from __future__ import annotations

import asyncio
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

_PROOF_PROTOCOL = b"Noise_NK_25519_ChaChaPoly_SHA256"
_CHALLENGE_SIZE = credentials_domain.KEY_BYTE_LENGTH + noise_domain.NOISE_AEAD_TAG_BYTES
_POLICY_VIOLATION = 1008

CLOSE_CODE_NORMAL = 1000
CLOSE_CODE_GOING_AWAY = 1001
CLOSE_CODE_PLUGIN_REPLACED = 4409
CLOSE_CODE_SESSION_NOT_FOUND = 4410

_CLEAN_CLOSE_CODES = frozenset({CLOSE_CODE_NORMAL, CLOSE_CODE_GOING_AWAY})
_LOGGER = logging.getLogger(__name__)
_SOCKET_LOGGER = logging.getLogger(f"{__name__}.socket")
_SOCKET_LOGGER.setLevel(logging.INFO)


class WebsocketsControlConnection:
    def __init__(self, connection: websockets.asyncio.client.ClientConnection) -> None:
        self._connection = connection
        self._request_ids = itertools.count(1)
        self._pending: dict[int, asyncio.Future[push_domain.Delivery]] = {}

    async def send_push(self, push: push_domain.Push) -> push_domain.Delivery:
        request_id = next(self._request_ids)
        reply = asyncio.Future[push_domain.Delivery]()
        self._pending[request_id] = reply
        try:
            await self._connection.send(control_rpc.encode_push(request_id, push))
            return await reply
        except websockets.exceptions.WebSocketException:
            return push_domain.Delivery.FAILED
        finally:
            self._pending.pop(request_id, None)

    async def recv_signal(self) -> domain.AppConnectSignal | None:
        while True:
            raw_text = await self._recv_text()
            if raw_text is None:
                return None
            try:
                message = control_rpc.parse_control_message(raw_text)
            except control_rpc.ControlProtocolError as exc:
                _LOGGER.warning("ignoring invalid relay control message: %s", exc)
                continue
            if isinstance(message, domain.AppConnectSignal):
                return message
            if message is not None:
                reply = self._pending.get(message.request_id)
                if reply is not None and not reply.done():
                    reply.set_result(message.delivery)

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
            raise domain.RelayTransportError(str(exc)) from exc

        if not isinstance(message, str):
            msg = "expected text frame on relay control websocket"
            raise domain.RelayTransportError(msg)
        return message

    async def close(self) -> None:
        for reply in self._pending.values():
            if not reply.done():
                reply.set_result(push_domain.Delivery.FAILED)
        self._pending.clear()
        try:
            await self._connection.close()
        except websockets.exceptions.WebSocketException as exc:
            raise domain.RelayTransportError(str(exc)) from exc


class WebsocketsDataConnection:
    def __init__(self, connection: websockets.asyncio.client.ClientConnection) -> None:
        self._connection = connection

    async def recv_bytes(self) -> bytes | None:
        try:
            message = await self._connection.recv()
        except websockets.exceptions.ConnectionClosed:
            return None
        except websockets.exceptions.WebSocketException as exc:
            raise domain.RelayTransportError(str(exc)) from exc

        if not isinstance(message, bytes):
            msg = "expected binary frame on relay data websocket"
            raise domain.RelayTransportError(msg)
        return message

    async def send_bytes(self, payload: bytes) -> None:
        try:
            await self._connection.send(payload)
        except websockets.exceptions.WebSocketException as exc:
            raise domain.RelayTransportError(str(exc)) from exc

    async def close(self) -> None:
        try:
            await self._connection.close(code=CLOSE_CODE_NORMAL)
        except websockets.exceptions.WebSocketException as exc:
            raise domain.RelayTransportError(str(exc)) from exc


class WebsocketsRelayTransport:
    def __init__(
        self, config: domain.RelayConfig, keypair: credentials_domain.KeyPair
    ) -> None:
        self._config = config
        self._keypair = keypair

    async def connect_control(self) -> WebsocketsControlConnection:
        return WebsocketsControlConnection(await self._open("control", b""))

    async def connect_data(self, session_id: str) -> WebsocketsDataConnection:
        if not re.fullmatch(r"[A-Za-z0-9_-]{1,128}", session_id):
            msg = "invalid relay session identifier"
            raise domain.RelayTransportError(msg)
        return WebsocketsDataConnection(
            await self._open("data", session_id.encode("ascii"))
        )

    async def _open(
        self, channel: str, payload: bytes
    ) -> websockets.asyncio.client.ClientConnection:
        try:
            connection = await websockets.asyncio.client.connect(
                f"{self._config.relay_url}/v2/plugin/{channel}",
                logger=_SOCKET_LOGGER,
                open_timeout=self._config.connect_timeout_seconds,
                close_timeout=1,
            )
        except (websockets.exceptions.WebSocketException, OSError) as exc:
            msg = f"relay connection failed ({type(exc).__name__})"
            raise domain.RelayTransportError(msg) from exc

        try:
            async with asyncio.timeout(domain.PROOF_TIMEOUT_SECONDS):
                await self._prove(connection, channel, payload)
        except asyncio.CancelledError:
            await connection.close()
            raise
        except (
            websockets.exceptions.WebSocketException,
            OSError,
            noise_domain.NoiseSessionError,
            domain.RelayTransportError,
        ) as exc:
            await connection.close(code=_POLICY_VIOLATION)
            msg = f"relay proof failed ({type(exc).__name__})"
            raise domain.RelayTransportError(msg) from exc
        return connection

    async def _prove(
        self,
        connection: websockets.asyncio.client.ClientConnection,
        channel: str,
        payload: bytes,
    ) -> None:
        await connection.send(self._keypair.public_key)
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
        await connection.send(proof.write_handshake_message(payload))
        if await connection.recv() != "ok":
            msg = "expected relay proof acknowledgment"
            raise domain.RelayTransportError(msg)
