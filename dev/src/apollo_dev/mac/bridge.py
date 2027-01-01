"""Lets one VM reach a stack, which the host opens only for itself.

It runs as a process of its own until its plan is changed or deleted, or the stack ends.
Docker gives the ports of a stack that has ended to others.
"""

from __future__ import annotations

import asyncio
import contextlib
import pathlib
import socket
import sys
import time
from typing import TYPE_CHECKING

import pydantic

from apollo_dev.stack import domain as stack_domain

if TYPE_CHECKING:
    from collections.abc import Callable

READY = "ready"
_CHUNK_BYTES = 65_536
_CHECK_SECONDS = 1.0

type _Address = tuple[str, int] | tuple[str, int, int, int]


class Plan(pydantic.BaseModel, frozen=True):
    id: str
    host: str
    guest: str
    tcp_ports: tuple[int, ...]
    udp_ports: tuple[int, ...]


async def _copy(reader: asyncio.StreamReader, writer: asyncio.StreamWriter) -> None:
    with contextlib.suppress(ConnectionError):
        while chunk := await reader.read(_CHUNK_BYTES):
            writer.write(chunk)
            await writer.drain()
    with contextlib.suppress(OSError):
        writer.write_eof()


async def _serve_tcp(plan: Plan, port: int) -> asyncio.Server:
    async def connect(
        reader: asyncio.StreamReader, writer: asyncio.StreamWriter
    ) -> None:
        with contextlib.closing(writer):
            if writer.get_extra_info("peername")[0] != plan.guest:
                return
            try:
                target = await asyncio.open_connection(stack_domain.LOOPBACK, port)
            except OSError:
                return
            with contextlib.closing(target[1]):
                await asyncio.gather(_copy(reader, target[1]), _copy(target[0], writer))

    return await asyncio.start_server(connect, plan.host, port)


class _Answers(asyncio.DatagramProtocol):
    def __init__(self, send_back: Callable[[bytes], None]) -> None:
        self._send_back = send_back

    def datagram_received(self, data: bytes, addr: _Address) -> None:
        del addr
        self._send_back(data)


class _Requests(asyncio.DatagramProtocol):
    def __init__(self, guest: str, port: int) -> None:
        self._guest = guest
        self._port = port
        self._loop = asyncio.get_running_loop()
        self._transport: asyncio.DatagramTransport | None = None
        self._targets: dict[_Address, asyncio.Task[asyncio.DatagramTransport]] = {}

    def connection_made(self, transport: asyncio.DatagramTransport) -> None:
        self._transport = transport

    def datagram_received(self, data: bytes, addr: _Address) -> None:
        if addr[0] != self._guest:
            return
        target = self._targets.get(addr)
        if target is None:
            target = self._loop.create_task(self._connect(addr))
            self._targets[addr] = target
        target.add_done_callback(lambda connected: connected.result().sendto(data))

    async def _connect(self, client: _Address) -> asyncio.DatagramTransport:
        def send_back(data: bytes) -> None:
            if self._transport is not None:
                self._transport.sendto(data, client)

        transport, _ = await self._loop.create_datagram_endpoint(
            lambda: _Answers(send_back), remote_addr=(stack_domain.LOOPBACK, self._port)
        )
        return transport


def read_plan(file: pathlib.Path) -> Plan | None:
    try:
        return Plan.model_validate_json(file.read_bytes())
    except (FileNotFoundError, pydantic.ValidationError):
        return None


def _is_stack_up(plan: Plan) -> bool:
    try:
        for port in plan.tcp_ports:
            socket.create_connection((stack_domain.LOOPBACK, port)).close()
    except ConnectionRefusedError:
        return False
    return True


def _wait_for_end(file: pathlib.Path, plan: Plan) -> None:
    while read_plan(file) == plan and _is_stack_up(plan):
        time.sleep(_CHECK_SECONDS)


async def serve(file: pathlib.Path) -> None:
    plan = read_plan(file)
    if plan is None:
        return
    loop = asyncio.get_running_loop()
    for port in plan.udp_ports:
        await loop.create_datagram_endpoint(
            lambda port=port: _Requests(plan.guest, port), local_addr=(plan.host, port)
        )
    servers = [await _serve_tcp(plan, port) for port in plan.tcp_ports]
    sys.stdout.write(f"{READY}\n")
    sys.stdout.flush()
    await asyncio.to_thread(_wait_for_end, file, plan)
    for server in servers:
        server.close()


if __name__ == "__main__":
    try:
        asyncio.run(serve(pathlib.Path(sys.argv[1])))
    except OSError as error:
        sys.exit(str(error))
