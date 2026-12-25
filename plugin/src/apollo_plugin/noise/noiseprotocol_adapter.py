from __future__ import annotations

import cryptography.exceptions
import noise.connection
import noise.exceptions

from apollo_plugin.noise import domain

_HANDSHAKE_ERRORS = (
    cryptography.exceptions.InvalidTag,
    noise.exceptions.NoiseHandshakeError,
    noise.exceptions.NoiseValueError,
    ValueError,
)


class NoiseProtocolCipherState:
    def __init__(self, connection: noise.connection.NoiseConnection) -> None:
        self._connection = connection

    @property
    def handshake_finished(self) -> bool:
        return bool(self._connection.handshake_finished)

    def write_handshake_message(self, payload: bytes) -> bytes:
        self._require_handshake_in_progress()
        if len(payload) > domain.NOISE_MAX_PLAINTEXT_BYTES:
            msg = (
                f"handshake payload size {len(payload)} exceeds maximum "
                f"{domain.NOISE_MAX_PLAINTEXT_BYTES} bytes"
            )
            raise domain.MessageTooLargeError(msg)
        try:
            return bytes(self._connection.write_message(payload))
        except _HANDSHAKE_ERRORS as exc:
            raise domain.NoiseHandshakeFailedError(str(exc)) from exc

    def read_handshake_message(self, message: bytes) -> bytes:
        self._require_handshake_in_progress()
        if len(message) > domain.NOISE_MAX_MESSAGE_BYTES:
            msg = (
                f"handshake message size {len(message)} exceeds maximum "
                f"{domain.NOISE_MAX_MESSAGE_BYTES} bytes"
            )
            raise domain.NoiseHandshakeFailedError(msg)
        try:
            return bytes(self._connection.read_message(message))
        except _HANDSHAKE_ERRORS as exc:
            raise domain.NoiseHandshakeFailedError(str(exc)) from exc

    def encrypt(self, plaintext: bytes) -> bytes:
        self._require_handshake_finished()
        if len(plaintext) > domain.NOISE_MAX_PLAINTEXT_BYTES:
            msg = (
                f"plaintext size {len(plaintext)} exceeds Noise transport limit "
                f"{domain.NOISE_MAX_PLAINTEXT_BYTES} bytes"
            )
            raise domain.MessageTooLargeError(msg)
        try:
            return bytes(self._connection.encrypt(plaintext))
        except noise.exceptions.NoiseMaxNonceError as exc:
            raise domain.NoiseStateError(str(exc)) from exc

    def decrypt(self, ciphertext: bytes) -> bytes:
        self._require_handshake_finished()
        if (
            len(ciphertext) < domain.NOISE_AEAD_TAG_BYTES
            or len(ciphertext) > domain.NOISE_MAX_MESSAGE_BYTES
        ):
            msg = f"invalid Noise ciphertext length: {len(ciphertext)}"
            raise domain.NoiseAuthenticationError(msg)
        try:
            return bytes(self._connection.decrypt(ciphertext))
        except noise.exceptions.NoiseInvalidMessage as exc:
            raise domain.NoiseAuthenticationError(str(exc)) from exc
        except noise.exceptions.NoiseMaxNonceError as exc:
            raise domain.NoiseStateError(str(exc)) from exc

    def handshake_hash(self) -> bytes:
        self._require_handshake_finished()
        return bytes(self._connection.get_handshake_hash())

    def _require_handshake_in_progress(self) -> None:
        if self.handshake_finished:
            msg = "Noise handshake already finished"
            raise domain.NoiseStateError(msg)

    def _require_handshake_finished(self) -> None:
        if not self.handshake_finished:
            msg = "Noise handshake is not finished"
            raise domain.NoiseStateError(msg)


class NoiseProtocolCipherFactory:
    def create(self, config: domain.NoiseHandshakeConfig) -> NoiseProtocolCipherState:
        connection = noise.connection.NoiseConnection.from_name(
            domain.NOISE_PROTOCOL_NAME.encode("ascii")
        )
        connection.set_as_responder()
        connection.set_keypair_from_private_bytes(
            noise.connection.Keypair.STATIC,
            config.local_static_private_key,
        )
        connection.set_psks(psk=config.psk)
        connection.set_prologue(domain.APOLLO_NOISE_PROLOGUE)
        connection.start_handshake()
        return NoiseProtocolCipherState(connection)
