from __future__ import annotations

from typing import TYPE_CHECKING

import noise.connection

from apollo_plugin.noise import domain, noiseprotocol_adapter

if TYPE_CHECKING:
    from apollo_plugin.relay import domain as relay_domain


def cipher(
    psk: bytes,
    remote_static_public_key: bytes,
    *,
    prologue: bytes = domain.APOLLO_NOISE_PROLOGUE,
    ephemeral_private_key: bytes | None = None,
) -> noiseprotocol_adapter.NoiseProtocolCipherState:
    connection = noise.connection.NoiseConnection.from_name(
        domain.NOISE_PROTOCOL_NAME.encode("ascii")
    )
    connection.set_as_initiator()
    connection.set_keypair_from_public_bytes(
        noise.connection.Keypair.REMOTE_STATIC, remote_static_public_key
    )
    if ephemeral_private_key is not None:
        connection.set_keypair_from_private_bytes(
            noise.connection.Keypair.EPHEMERAL, ephemeral_private_key
        )
    connection.set_psks(psk=psk)
    connection.set_prologue(prologue)
    connection.start_handshake()
    return noiseprotocol_adapter.NoiseProtocolCipherState(connection)


async def handshake(
    transport: relay_domain.DataChannel,
    cipher_state: domain.NoiseCipherState,
    *,
    initial_payload: bytes = b"",
) -> tuple[domain.NoiseEncryptedChannel, bytes]:
    session = domain.NoiseSession(cipher_state)
    first_message = session.write_handshake_message(initial_payload)
    await transport.send_bytes(first_message)

    reply_message = await transport.recv_bytes()
    if reply_message is None:
        msg = "peer closed before completing Noise handshake"
        raise domain.NoiseHandshakeFailedError(msg)

    received_payload = session.read_handshake_message(reply_message)
    return domain.NoiseEncryptedChannel(transport, session), received_payload
