from __future__ import annotations

import asyncio
import itertools
import logging

import websockets.asyncio.client
import websockets.exceptions

from apollo_plugin.push import domain as push_domain
from apollo_plugin.relay import control_rpc, domain

CONTROL_WS_PATH_TEMPLATE = "/v1/plugin/control/{mailbox_id}"
DATA_WS_PATH_TEMPLATE = "/v1/plugin/data/{mailbox_id}/{session_id}"

CLOSE_CODE_NORMAL = 1000
CLOSE_CODE_GOING_AWAY = 1001
CLOSE_CODE_PLUGIN_REPLACED = 4409
CLOSE_CODE_SESSION_NOT_FOUND = 4410

_CLEAN_CLOSE_CODES = frozenset({CLOSE_CODE_NORMAL, CLOSE_CODE_GOING_AWAY})
_LOGGER = logging.getLogger(__name__)
_CONTROL_LOGGER = logging.getLogger(f"{__name__}.control")
_CONTROL_LOGGER.setLevel(logging.INFO)


def build_control_ws_url(relay_url: str, mailbox_id: str) -> str:
    path = CONTROL_WS_PATH_TEMPLATE.format(mailbox_id=mailbox_id)
    return f"{relay_url.rstrip('/')}{path}"


def build_data_ws_url(relay_url: str, mailbox_id: str, session_id: str) -> str:
    path = DATA_WS_PATH_TEMPLATE.format(mailbox_id=mailbox_id, session_id=session_id)
    return f"{relay_url.rstrip('/')}{path}"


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
            reason = exc.rcvd.reason if exc.rcvd is not None else ""
            if code in _CLEAN_CLOSE_CODES:
                return None
            detail = f" (reason: {reason})" if reason else ""
            if code == CLOSE_CODE_PLUGIN_REPLACED:
                msg = f"websocket closed with code {code}{detail}"
                raise domain.RelayConnectionReplacedError(msg) from exc
            msg = f"websocket closed with code {code}{detail}"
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
    def __init__(self, connect_timeout_seconds: float) -> None:
        self._connect_timeout_seconds = connect_timeout_seconds

    async def connect_control(
        self,
        relay_url: str,
        mailbox_id: str,
    ) -> WebsocketsControlConnection:
        url = build_control_ws_url(relay_url, mailbox_id)
        connection = await self._open(url, logger=_CONTROL_LOGGER)
        return WebsocketsControlConnection(connection)

    async def connect_data(
        self,
        relay_url: str,
        mailbox_id: str,
        session_id: str,
    ) -> WebsocketsDataConnection:
        url = build_data_ws_url(relay_url, mailbox_id, session_id)
        connection = await self._open(url)
        return WebsocketsDataConnection(connection)

    async def _open(
        self, url: str, *, logger: logging.Logger | None = None
    ) -> websockets.asyncio.client.ClientConnection:
        try:
            return await websockets.asyncio.client.connect(
                url,
                logger=logger,
                open_timeout=self._connect_timeout_seconds,
            )
        except (websockets.exceptions.WebSocketException, OSError, TimeoutError) as exc:
            raise domain.RelayTransportError(str(exc)) from exc
