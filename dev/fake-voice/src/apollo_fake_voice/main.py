from __future__ import annotations

import asyncio
import contextlib
import dataclasses
import ipaddress
import logging
import os
import secrets
import signal
import time
from typing import TYPE_CHECKING

from aiohttp import web

from apollo_fake_voice.calls import desk, http_adapter, media_loop, webrtc_adapter

if TYPE_CHECKING:
    from collections.abc import Mapping

    from apollo_fake_voice.calls import sdp

DEFAULT_HOST = "127.0.0.1"
DEFAULT_PORT = 8000
ANY_PORT = range(1)

_HIGHEST_PORT = 65_535
_LOGGERS_WITH_ADDRESSES = ("aioice", "aiortc")
_LOGGER = logging.getLogger(__name__)


@dataclasses.dataclass(frozen=True)
class ServerConfig:
    host: str
    port: int
    advertised_addresses: tuple[sdp.Address, ...]
    media_ports: range


class SystemClock:
    def now_unix_seconds(self) -> int:
        return int(time.time())

    def monotonic_seconds(self) -> float:
        return time.monotonic()


class RandomIdGenerator:
    def next_id(self, prefix: str) -> str:
        return f"{prefix}_{secrets.token_hex(12)}"


def load_config(env: Mapping[str, str] | None = None) -> ServerConfig:
    source = os.environ if env is None else env
    addresses = source.get("FAKE_VOICE_ADVERTISED_ADDRESSES", "").split(",")
    return ServerConfig(
        host=source.get("FAKE_VOICE_HOST", DEFAULT_HOST),
        port=int(source.get("FAKE_VOICE_PORT", str(DEFAULT_PORT))),
        advertised_addresses=tuple(
            ipaddress.ip_address(address.strip())
            for address in addresses
            if address.strip()
        ),
        media_ports=_parse_ports(source.get("FAKE_VOICE_MEDIA_PORTS", "")),
    )


def _parse_ports(raw: str) -> range:
    if not raw.strip():
        return ANY_PORT
    first, _, last = raw.partition("-")
    ports = range(int(first), int(last or first) + 1)
    if not ports or ports[0] < 1 or ports[-1] > _HIGHEST_PORT:
        msg = f"Not a port range such as 40000-40019: {raw!r}"
        raise ValueError(msg)
    return ports


async def serve(config: ServerConfig) -> None:
    connector = webrtc_adapter.WebRtcConnector(
        webrtc_adapter.MediaSettings(advertised_addresses=config.advertised_addresses)
    )
    voice_desk = desk.VoiceDesk(connector, SystemClock(), RandomIdGenerator())
    runner = web.AppRunner(http_adapter.create_app(voice_desk), access_log=None)
    await runner.setup()
    stopped = asyncio.Event()
    for signal_number in (signal.SIGINT, signal.SIGTERM):
        asyncio.get_running_loop().add_signal_handler(signal_number, stopped.set)
    try:
        await web.TCPSite(runner, config.host, config.port).start()
        _LOGGER.info("Fake voice listening on %s:%s", config.host, config.port)
        await stopped.wait()
    finally:
        await connector.hang_up_all("server_stopped")
        await runner.cleanup()


def main() -> None:
    logging.basicConfig(level=logging.INFO, format="%(levelname)s %(message)s")
    for name in _LOGGERS_WITH_ADDRESSES:
        logging.getLogger(name).setLevel(logging.WARNING)
    config = load_config()
    with contextlib.suppress(KeyboardInterrupt):
        asyncio.run(
            serve(config),
            loop_factory=lambda: media_loop.MediaPortLoop(config.media_ports),
        )


if __name__ == "__main__":
    main()
