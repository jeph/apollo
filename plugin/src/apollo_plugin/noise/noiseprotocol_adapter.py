from __future__ import annotations

import cryptography.exceptions
import noise.connection
import noise.exceptions

from apollo_plugin.noise import domain

_HANDSHAKE_ERRORS = (
    cryptography.exceptions.InvalidTag,
    noise.exceptions.NoiseHandshakeError,
    noise.exceptions.NoiseInvalidMessage,
    noise.exceptions.NoiseValueError,
    noise.exceptions.NoiseValidationError,
    noise.exceptions.NoisePSKError,
    ValueError,
)
_ENCRYPT_ERRORS = (
    noise.exceptions.NoiseHandshakeError,
    noise.exceptions.NoiseInvalidMessage,
    noise.exceptions.NoiseMaxNonceError,
    noise.exceptions.NoiseValueError,
    ValueError,
)
_DECRYPT_AUTH_ERRORS = (
    cryptography.exceptions.InvalidTag,
    noise.exceptions.NoiseInvalidMessage,
    noise.exceptions.NoiseValueError,
    ValueError,
)
_DECRYPT_STATE_ERRORS = (
    noise.exceptions.NoiseHandshakeError,
    noise.exceptions.NoiseMaxNonceError,
)


class NoiseProtocolCipherState:
    def __init__(self, connection: noise.connection.NoiseConnection) -> None:
        self._connection = connection

    @property
    def handshake_finished(self) -> bool:
        return bool(self._connection.handshake_finished)

    def write_handshake_message(self, payload: bytes = b"") -> bytes:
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
        except _ENCRYPT_ERRORS as exc:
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
        except _DECRYPT_AUTH_ERRORS as exc:
            raise domain.NoiseAuthenticationError(str(exc)) from exc
        except _DECRYPT_STATE_ERRORS as exc:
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


def _configure_role(
    connection: noise.connection.NoiseConnection,
    config: domain.NoiseHandshakeConfig,
) -> None:
    if config.role == domain.NoiseRole.INITIATOR:
        connection.set_as_initiator()
        if config.remote_static_public_key is None:
            msg = "initiator requires remote_static_public_key"
            raise domain.NoiseHandshakeFailedError(msg)
        connection.set_keypair_from_public_bytes(
            noise.connection.Keypair.REMOTE_STATIC,
            config.remote_static_public_key,
        )
        return

    connection.set_as_responder()
    if config.local_static_private_key is None:
        msg = "responder requires local_static_private_key"
        raise domain.NoiseHandshakeFailedError(msg)
    connection.set_keypair_from_private_bytes(
        noise.connection.Keypair.STATIC,
        config.local_static_private_key,
    )


class NoiseProtocolCipherFactory:
    def create(self, config: domain.NoiseHandshakeConfig) -> NoiseProtocolCipherState:
        connection = noise.connection.NoiseConnection.from_name(
            domain.NOISE_PROTOCOL_NAME.encode("ascii")
        )
        _configure_role(connection, config)
        if config.ephemeral_private_key is not None:
            connection.set_keypair_from_private_bytes(
                noise.connection.Keypair.EPHEMERAL,
                config.ephemeral_private_key,
            )
        connection.set_psks(psk=config.psk)
        if config.prologue:
            connection.set_prologue(config.prologue)
        connection.start_handshake()
        return NoiseProtocolCipherState(connection)
