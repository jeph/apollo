from __future__ import annotations

import asyncio
import socket

import pytest

from apollo_fake_voice.calls import media_loop


class TestMediaPortLoop:
    def test_should_bind_inside_the_range_until_it_is_full(self) -> None:
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as probe:
            probe.bind(("127.0.0.1", 0))
            taken = probe.getsockname()[1]
            free = find_free_port()
            step = free - taken
            only_these = range(taken, free + step, step)
            with asyncio.Runner(
                loop_factory=lambda: media_loop.MediaPortLoop(only_these)
            ) as runner:
                bound = runner.run(bind_one())
                with pytest.raises(OSError, match="No free UDP port"):
                    runner.run(bind_two())

        assert bound == free

    def test_should_keep_a_port_open_for_the_last_packets_of_a_call(self) -> None:
        port = find_free_port()

        async def call_and_hang_up() -> None:
            call, _ = await asyncio.get_running_loop().create_datagram_endpoint(
                asyncio.DatagramProtocol, local_addr=("127.0.0.1", 0)
            )
            assert call.get_extra_info("sockname") == ("127.0.0.1", port)
            call.close()

        with (
            socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as client,
            asyncio.Runner(
                loop_factory=lambda: media_loop.MediaPortLoop(range(port, port + 1))
            ) as runner,
        ):
            client.connect(("127.0.0.1", port))
            client.settimeout(0.2)
            runner.run(call_and_hang_up())
            client.send(b"last packet")
            with pytest.raises(TimeoutError):
                client.recv(1)
            runner.run(call_and_hang_up())


def find_free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as probe:
        probe.bind(("127.0.0.1", 0))
        port = probe.getsockname()[1]
    assert isinstance(port, int)
    return port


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
