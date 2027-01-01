from __future__ import annotations

import asyncio
import contextlib
import logging
import secrets
import signal
import time

from aiohttp import web

from apollo_fake_voice import config
from apollo_fake_voice.calls import (
    desk,
    http_adapter,
    media_loop,
    peer,
    webrtc_adapter,
)
from apollo_fake_voice.checks import desk as checks_desk
from apollo_fake_voice.skydive import desk as skydive_desk
from apollo_fake_voice.skydive import webrtc_adapter as skydive_webrtc_adapter

_LOGGERS_WITH_ADDRESSES = ("aioice", "aiortc")
_LOGGER = logging.getLogger(__name__)


class SystemClock:
    def now_unix_seconds(self) -> int:
        return int(time.time())

    def now_unix_ms(self) -> int:
        return time.time_ns() // 1_000_000

    def monotonic_seconds(self) -> float:
        return time.monotonic()


class RandomIdGenerator:
    def next_id(self, prefix: str) -> str:
        return f"{prefix}_{secrets.token_hex(12)}"


async def serve(settings: config.ServerConfig) -> None:
    media = peer.MediaSettings(advertised_addresses=settings.advertised_addresses)
    clock, ids = SystemClock(), RandomIdGenerator()
    connector = webrtc_adapter.WebRtcConnector(media)
    voice_desk = desk.VoiceDesk(connector, clock, ids)
    check_desk = checks_desk.CheckDesk(voice_desk.usage, asyncio.sleep)
    pilot_connector = skydive_webrtc_adapter.WebRtcConnector(media, clock, ids)
    pilot_desk = skydive_desk.SkydiveDesk(pilot_connector, clock, ids, voice_desk.usage)
    runner = web.AppRunner(
        http_adapter.create_app(voice_desk, check_desk, pilot_desk), access_log=None
    )
    await runner.setup()
    stopped = asyncio.Event()
    for signal_number in (signal.SIGINT, signal.SIGTERM):
        asyncio.get_running_loop().add_signal_handler(signal_number, stopped.set)
    try:
        await web.TCPSite(runner, settings.host, settings.port).start()
        _LOGGER.info("Fake voice listening on %s:%s", settings.host, settings.port)
        await stopped.wait()
    finally:
        await connector.hang_up_all("server_stopped")
        await pilot_connector.hang_up_all("server_stopped")
        await runner.cleanup()


def main() -> None:
    logging.basicConfig(level=logging.INFO, format="%(levelname)s %(message)s")
    for name in _LOGGERS_WITH_ADDRESSES:
        logging.getLogger(name).setLevel(logging.WARNING)
    settings = config.load_config()
    with contextlib.suppress(KeyboardInterrupt):
        asyncio.run(
            serve(settings),
            loop_factory=lambda: media_loop.MediaPortLoop(settings.media_ports),
        )
