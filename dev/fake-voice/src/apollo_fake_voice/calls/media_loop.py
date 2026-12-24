from __future__ import annotations

import asyncio
from typing import TYPE_CHECKING, override

if TYPE_CHECKING:
    import socket
    from collections.abc import Callable


class MediaPortLoop(asyncio.SelectorEventLoop):
    """Binds WebRTC's UDP sockets inside a fixed range, which aiortc cannot do."""

    def __init__(self, media_ports: range) -> None:
        super().__init__()
        self._media_ports = media_ports

    @override
    async def create_datagram_endpoint[P: asyncio.BaseProtocol](
        self,
        protocol_factory: Callable[[], P],
        local_addr: tuple[str, int] | str | None = None,
        remote_addr: tuple[str, int] | str | None = None,
        *,
        family: int = 0,
        proto: int = 0,
        flags: int = 0,
        reuse_port: bool | None = None,
        allow_broadcast: bool | None = None,
        sock: socket.socket | None = None,
    ) -> tuple[asyncio.DatagramTransport, P]:
        async def bind(
            address: tuple[str, int] | str | None,
        ) -> tuple[asyncio.DatagramTransport, P]:
            return await super(MediaPortLoop, self).create_datagram_endpoint(
                protocol_factory,
                address,
                remote_addr,
                family=family,
                proto=proto,
                flags=flags,
                reuse_port=reuse_port,
                allow_broadcast=allow_broadcast,
                sock=sock,
            )

        if not isinstance(local_addr, tuple) or local_addr[1] != 0:
            return await bind(local_addr)
        for port in self._media_ports:
            try:
                return await bind((local_addr[0], port))
            except OSError:
                continue
        msg = f"No free UDP port on {local_addr[0]} in {self._media_ports}."
        raise OSError(msg)
