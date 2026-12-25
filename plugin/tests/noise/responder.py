from __future__ import annotations

import json
import sys

from apollo_plugin.credentials import crypto_adapter
from apollo_plugin.noise import domain, noiseprotocol_adapter
from apollo_plugin.rpc import message_codec


def _send(**message: object) -> None:
    sys.stdout.write(json.dumps(message) + "\n")
    sys.stdout.flush()


def _handshake(psk: bytes) -> domain.NoiseSession | None:
    key_pair = crypto_adapter.X25519KeyPairGenerator().generate()
    _send(public_key=key_pair.public_key.hex())
    cipher = noiseprotocol_adapter.NoiseProtocolCipherFactory().create(
        domain.NoiseHandshakeConfig(
            role=domain.NoiseRole.RESPONDER,
            psk=psk,
            local_static_private_key=key_pair.private_key,
        ),
    )
    session = domain.NoiseSession(cipher)
    line = sys.stdin.readline()
    if not line:
        return None
    try:
        payload = session.read_handshake_message(bytes.fromhex(line.strip()))
    except domain.NoiseHandshakeFailedError as error:
        _send(handshake_error=str(error))
        return None
    reply = session.write_handshake_message(b"python-responder:" + payload)
    _send(hs2=reply.hex(), handshake_hash=session.handshake_hash().hex())
    return session


def main() -> None:
    mode, psk = sys.argv[1:]
    session = _handshake(bytes.fromhex(psk))
    if session is None:
        return
    for line in sys.stdin:
        if not line.strip():
            continue
        try:
            message = session.decrypt_frame(bytes.fromhex(line))
        except domain.NoiseAuthenticationError as error:
            _send(auth_error=str(error))
            continue
        if message is None:
            continue
        reply = b"py-echo:" + message
        if mode == "rpc":
            request = message_codec.decode(message)
            reply = message_codec.encode({"result": request["params"]})
        frames = session.encrypt_message(reply)
        if mode == "tamper_reply":
            corrupted = bytearray(frames[0])
            corrupted[0] ^= 0x80
            frames[0] = bytes(corrupted)
        _send(frames=[frame.hex() for frame in frames])


if __name__ == "__main__":
    main()
