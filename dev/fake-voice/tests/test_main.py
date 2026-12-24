from __future__ import annotations

import asyncio
import ipaddress
import socket

import pytest

from apollo_fake_voice import main
from apollo_fake_voice.calls import media_loop


class TestLoadConfig:
    def test_should_read_every_setting(self) -> None:
        actual = main.load_config(
            {
                "FAKE_VOICE_HOST": "192.0.2.1",
                "FAKE_VOICE_PORT": "8100",
                "FAKE_VOICE_ADVERTISED_ADDRESSES": "127.0.0.1, 10.0.2.2",
                "FAKE_VOICE_MEDIA_PORTS": "40000-40019",
            }
        )

        assert actual == main.ServerConfig(
            host="192.0.2.1",
            port=8100,
            advertised_addresses=(
                ipaddress.ip_address("127.0.0.1"),
                ipaddress.ip_address("10.0.2.2"),
            ),
            media_ports=range(40_000, 40_020),
        )

    @pytest.mark.parametrize("ports", ["0-5", "40019-40000", "65530-65536", "many"])
    def test_should_reject_an_impossible_port_range(self, ports: str) -> None:
        with pytest.raises(ValueError, match=r"port range|invalid literal"):
            main.load_config({"FAKE_VOICE_MEDIA_PORTS": ports})


class TestMediaPortLoop:
    def test_should_bind_inside_the_range_until_it_is_full(self) -> None:
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as probe:
            probe.bind(("127.0.0.1", 0))
            taken = probe.getsockname()[1]
            with asyncio.Runner(
                loop_factory=lambda: media_loop.MediaPortLoop(range(taken, taken + 2))
            ) as runner:
                bound = runner.run(bind_one())
                with pytest.raises(OSError, match="No free UDP port"):
                    runner.run(bind_two())

        assert bound == taken + 1


async def bind_one() -> int:
    loop = asyncio.get_running_loop()
    transport, _ = await loop.create_datagram_endpoint(
        asyncio.DatagramProtocol, local_addr=("127.0.0.1", 0)
    )
    port = transport.get_extra_info("sockname")[1]
    assert isinstance(port, int)
    transport.close()
    await asyncio.sleep(0)
    return port


async def bind_two() -> None:
    loop = asyncio.get_running_loop()
    transports = []
    try:
        for _ in range(2):
            transport, _ = await loop.create_datagram_endpoint(
                asyncio.DatagramProtocol, local_addr=("127.0.0.1", 0)
            )
            transports.append(transport)
    finally:
        for transport in transports:
            transport.close()
