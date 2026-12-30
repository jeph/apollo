from __future__ import annotations

import asyncio
from typing import TYPE_CHECKING

import jsonrpcclient
from tests.noise import initiator, memory_channel

from apollo_plugin.rpc import domain as rpc_domain
from apollo_plugin.rpc import message_codec

if TYPE_CHECKING:
    from apollo_plugin.noise import domain as noise_domain
    from apollo_plugin.relay import domain as relay_domain
    from apollo_plugin.rpc import session_handler

HELLO = message_codec.encode(
    jsonrpcclient.request(
        "hello", {"protocol_version": rpc_domain.PROTOCOL_VERSION}, id="hello"
    )
)


async def connect(
    handler: session_handler.NoiseRpcSessionHandler,
    signal: relay_domain.AppConnectSignal,
    *,
    psk: bytes,
    public_key: bytes,
    first_message: bytes = HELLO,
) -> tuple[noise_domain.NoiseEncryptedChannel, bytes, asyncio.Task[None]]:
    session = handler.admit(signal)
    assert session is not None
    device, plugin = memory_channel.channel_pair()
    serving = asyncio.create_task(session(plugin))
    cipher = initiator.cipher(psk, public_key)
    channel, reply = await initiator.handshake(
        device, cipher, initial_payload=first_message
    )
    return channel, reply, serving
