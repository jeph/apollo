from __future__ import annotations

import asyncio

from tests.noise import initiator as noise_initiator

from apollo_plugin.credentials import crypto_adapter
from apollo_plugin.noise import domain, noiseprotocol_adapter


class MemoryChannel:
    def __init__(
        self,
        inbound: asyncio.Queue[bytes | None],
        outbound: asyncio.Queue[bytes | None],
    ) -> None:
        self._inbound = inbound
        self._outbound = outbound
        self.closed = False
        self.receiving = asyncio.Event()
        self.sent_frames: list[bytes] = []

    async def recv_bytes(self) -> bytes | None:
        self.receiving.set()
        return await self._inbound.get()

    async def send_bytes(self, payload: bytes) -> None:
        self.sent_frames.append(payload)
        await self._outbound.put(payload)

    async def close(self) -> None:
        if not self.closed:
            self.closed = True
            await self._outbound.put(None)


def channel_pair() -> tuple[MemoryChannel, MemoryChannel]:
    a_to_b: asyncio.Queue[bytes | None] = asyncio.Queue()
    b_to_a: asyncio.Queue[bytes | None] = asyncio.Queue()
    return (
        MemoryChannel(inbound=b_to_a, outbound=a_to_b),
        MemoryChannel(inbound=a_to_b, outbound=b_to_a),
    )


def completed_sessions(
    *,
    framing_config: domain.FramingConfig = domain.DEFAULT_FRAMING_CONFIG,
) -> tuple[domain.NoiseSession, domain.NoiseSession]:
    keypair = crypto_adapter.X25519KeyPairGenerator().generate()
    psk = bytes([0x42] * 32)
    factory = noiseprotocol_adapter.NoiseProtocolCipherFactory()

    initiator = domain.NoiseSession(
        noise_initiator.cipher(psk, keypair.public_key),
        framing_config,
    )
    responder = domain.NoiseSession(
        factory.create(
            domain.NoiseHandshakeConfig(
                psk=psk,
                local_static_private_key=keypair.private_key,
            )
        ),
        framing_config,
    )

    msg1 = initiator.write_handshake_message(b"")
    responder.read_handshake_message(msg1)
    msg2 = responder.write_handshake_message(b"")
    initiator.read_handshake_message(msg2)
    return initiator, responder


def encrypted_channel_pair() -> tuple[
    domain.NoiseEncryptedChannel, domain.NoiseEncryptedChannel
]:
    device_session, plugin_session = completed_sessions()
    device, plugin = channel_pair()
    return (
        domain.NoiseEncryptedChannel(device, device_session),
        domain.NoiseEncryptedChannel(plugin, plugin_session),
    )
