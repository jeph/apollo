from __future__ import annotations

import asyncio
import socket
from typing import TYPE_CHECKING, override

if TYPE_CHECKING:
    from collections.abc import Callable

type _Address = tuple[str, int]

_LARGEST_DATAGRAM = 65_535


class MediaPortLoop(asyncio.SelectorEventLoop):
    """Binds WebRTC's UDP sockets inside a fixed range, which aiortc cannot do.

    A port stays open after its call. Otherwise the last packets of a client would
    find it closed, and OrbStack stops forwarding a port that answers that way.
    """

    def __init__(self, media_ports: range) -> None:
        super().__init__()
        self._media_ports = media_ports
        self._open_ports: dict[_Address, socket.socket] = {}
        self._in_use: dict[_Address, socket.socket] = {}

    @override
    async def create_datagram_endpoint[P: asyncio.BaseProtocol](
        self,
        protocol_factory: Callable[[], P],
        local_addr: _Address | str | None = None,
        remote_addr: _Address | str | None = None,
        *,
        family: int = 0,
        proto: int = 0,
        flags: int = 0,
        reuse_port: bool | None = None,
        allow_broadcast: bool | None = None,
        sock: socket.socket | None = None,
    ) -> tuple[asyncio.DatagramTransport, P]:
        if any(self._media_ports) and isinstance(local_addr, tuple):
            host, port = local_addr
            if port == 0:
                sock = self._take_port(host)
                local_addr = None
        return await super().create_datagram_endpoint(
            protocol_factory,
            local_addr,
            remote_addr,
            family=0 if sock is not None else family,
            proto=proto,
            flags=flags,
            reuse_port=reuse_port,
            allow_broadcast=allow_broadcast,
            sock=sock,
        )

    @override
    def close(self) -> None:
        super().close()
        for open_port in self._open_ports.values():
            open_port.close()

    def _take_port(self, host: str) -> socket.socket:
        for port in self._media_ports:
            address = (host, port)
            if address in self._in_use and self._in_use[address].fileno() != -1:
                continue
            try:
                open_port = self._open_ports.get(address) or _bind(address)
            except OSError:
                continue
            self._open_ports[address] = open_port
            _forget_waiting_packets(open_port)
            self._in_use[address] = open_port.dup()
            return self._in_use[address]
        msg = f"No free UDP port on {host} in {self._media_ports}."
        raise OSError(msg)


def _bind(address: _Address) -> socket.socket:
    [(family, kind, protocol, _, full_address), *_] = socket.getaddrinfo(
        *address, type=socket.SOCK_DGRAM
    )
    open_port = socket.socket(family, kind, protocol)
    open_port.settimeout(0)
    try:
        open_port.bind(full_address)
    except OSError:
        open_port.close()
        raise
    return open_port


def _forget_waiting_packets(open_port: socket.socket) -> None:
    while True:
        try:
            open_port.recv(_LARGEST_DATAGRAM)
        except BlockingIOError:
            return
