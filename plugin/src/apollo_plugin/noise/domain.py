from __future__ import annotations

import dataclasses
import zlib
from typing import TYPE_CHECKING, NoReturn, Protocol

from apollo_plugin.credentials import domain as credentials_domain
from apollo_plugin.noise import compression_dictionary

if TYPE_CHECKING:
    from apollo_plugin.relay import domain as relay_domain

NOISE_PROTOCOL_NAME = "Noise_NKpsk0_25519_ChaChaPoly_SHA256"
APOLLO_NOISE_PROLOGUE = b"apollo-noise-v1"

NOISE_MAX_MESSAGE_BYTES = 65_535
NOISE_AEAD_TAG_BYTES = 16
NOISE_MAX_PLAINTEXT_BYTES = NOISE_MAX_MESSAGE_BYTES - NOISE_AEAD_TAG_BYTES

FRAME_HEADER_BYTES = 1
FRAME_FLAG_FINAL = 0x00
FRAME_FLAG_MORE = 0x01
FRAME_FLAG_FINAL_COMPRESSED = 0x02
MAX_CHUNK_PAYLOAD_BYTES = NOISE_MAX_PLAINTEXT_BYTES - FRAME_HEADER_BYTES
DEFAULT_MAX_MESSAGE_BYTES = 16 * 1024 * 1024


class NoiseSessionError(Exception):
    pass


class NoiseHandshakeFailedError(NoiseSessionError):
    pass


class NoiseAuthenticationError(NoiseSessionError):
    pass


class NoiseStateError(NoiseSessionError):
    pass


class InvalidFrameError(NoiseSessionError):
    pass


class MessageTooLargeError(NoiseSessionError):
    pass


class TruncatedMessageError(NoiseSessionError):
    pass


@dataclasses.dataclass(frozen=True)
class FramingConfig:
    max_chunk_payload_bytes: int = MAX_CHUNK_PAYLOAD_BYTES
    max_message_bytes: int = DEFAULT_MAX_MESSAGE_BYTES


DEFAULT_FRAMING_CONFIG = FramingConfig()


@dataclasses.dataclass(frozen=True)
class NoiseHandshakeConfig:
    psk: bytes
    local_static_private_key: bytes

    def __post_init__(self) -> None:
        credentials_domain.require_key_length(
            credentials_domain.KeyField.DEVICE_PSK,
            self.psk,
        )
        credentials_domain.require_key_length(
            credentials_domain.KeyField.PRIVATE_KEY,
            self.local_static_private_key,
        )


def compress(message: bytes) -> bytes:
    compressor = zlib.compressobj(zdict=compression_dictionary.DICTIONARY)
    return compressor.compress(message) + compressor.flush()


def decompress(compressed: bytes, *, max_message_bytes: int) -> bytes:
    decompressor = zlib.decompressobj(zdict=compression_dictionary.DICTIONARY)
    try:
        message = decompressor.decompress(compressed, max_message_bytes + 1)
    except zlib.error as exc:
        msg = "compressed message is corrupt"
        raise InvalidFrameError(msg) from exc
    if len(message) > max_message_bytes:
        msg = f"decompressed message exceeds maximum {max_message_bytes} bytes"
        raise MessageTooLargeError(msg)
    if not decompressor.eof or decompressor.unused_data:
        msg = "compressed message has an invalid length"
        raise InvalidFrameError(msg)
    return message


def encode_message(
    payload: bytes,
    config: FramingConfig = DEFAULT_FRAMING_CONFIG,
) -> list[bytes]:
    if len(payload) > config.max_message_bytes:
        msg = (
            f"message size {len(payload)} exceeds maximum "
            f"{config.max_message_bytes} bytes"
        )
        raise MessageTooLargeError(msg)
    compressed = compress(payload)
    if len(compressed) >= len(payload):
        return encode_chunks(payload, config)
    return encode_chunks(compressed, config, final_flag=FRAME_FLAG_FINAL_COMPRESSED)


def encode_chunks(
    payload: bytes,
    config: FramingConfig = DEFAULT_FRAMING_CONFIG,
    *,
    final_flag: int = FRAME_FLAG_FINAL,
) -> list[bytes]:
    if not payload:
        return [bytes([final_flag])]

    chunk_size = config.max_chunk_payload_bytes
    total_len = len(payload)
    frames: list[bytes] = []
    for offset in range(0, total_len, chunk_size):
        end = offset + chunk_size
        flag = FRAME_FLAG_MORE if end < total_len else final_flag
        frames.append(bytes([flag]) + payload[offset:end])
    return frames


class FrameReassembler:
    def __init__(self, config: FramingConfig = DEFAULT_FRAMING_CONFIG) -> None:
        self._config = config
        self._buffer = bytearray()

    @property
    def has_pending(self) -> bool:
        return bool(self._buffer)

    def reset(self) -> None:
        self._buffer.clear()

    def feed(self, frame: bytes) -> bytes | None:
        if not frame:
            self._fail(InvalidFrameError, "received empty framed Noise plaintext")

        flag = frame[0]
        if flag not in (
            FRAME_FLAG_FINAL,
            FRAME_FLAG_MORE,
            FRAME_FLAG_FINAL_COMPRESSED,
        ):
            self._fail(InvalidFrameError, f"unsupported chunk frame flag: 0x{flag:02x}")

        chunk_size = len(frame) - FRAME_HEADER_BYTES
        if chunk_size > self._config.max_chunk_payload_bytes:
            self._fail(
                InvalidFrameError,
                f"chunk payload size {chunk_size} exceeds maximum "
                f"{self._config.max_chunk_payload_bytes} bytes",
            )

        if flag == FRAME_FLAG_MORE and chunk_size == 0:
            self._fail(InvalidFrameError, "continuation chunk must not be empty")
        if flag == FRAME_FLAG_FINAL and not self._buffer:
            return frame[FRAME_HEADER_BYTES:]

        next_size = len(self._buffer) + chunk_size
        if next_size > self._config.max_message_bytes:
            self._fail(
                MessageTooLargeError,
                f"reassembled message size {next_size} exceeds maximum "
                f"{self._config.max_message_bytes} bytes",
            )

        self._buffer.extend(memoryview(frame)[FRAME_HEADER_BYTES:])
        if flag == FRAME_FLAG_MORE:
            return None

        assembled = bytes(self._buffer)
        self.reset()
        if flag == FRAME_FLAG_FINAL:
            return assembled
        return decompress(assembled, max_message_bytes=self._config.max_message_bytes)

    def _fail(self, error_cls: type[NoiseSessionError], message: str) -> NoReturn:
        self.reset()
        raise error_cls(message)


class NoiseCipherState(Protocol):
    @property
    def handshake_finished(self) -> bool: ...

    def write_handshake_message(self, payload: bytes) -> bytes: ...

    def read_handshake_message(self, message: bytes) -> bytes: ...

    def encrypt(self, plaintext: bytes) -> bytes: ...

    def decrypt(self, ciphertext: bytes) -> bytes: ...

    def handshake_hash(self) -> bytes: ...


class NoiseCipherFactory(Protocol):
    def create(self, config: NoiseHandshakeConfig) -> NoiseCipherState: ...


class NoiseSession:
    def __init__(
        self,
        cipher: NoiseCipherState,
        framing_config: FramingConfig = DEFAULT_FRAMING_CONFIG,
    ) -> None:
        self._cipher = cipher
        self._framing_config = framing_config
        self._reassembler = FrameReassembler(framing_config)

    @property
    def handshake_finished(self) -> bool:
        return self._cipher.handshake_finished

    @property
    def has_pending_chunks(self) -> bool:
        return self._reassembler.has_pending

    def handshake_hash(self) -> bytes:
        return self._cipher.handshake_hash()

    def write_handshake_message(self, payload: bytes) -> bytes:
        return self._cipher.write_handshake_message(payload)

    def read_handshake_message(self, message: bytes) -> bytes:
        return self._cipher.read_handshake_message(message)

    def encrypt_message(self, payload: bytes) -> list[bytes]:
        chunks = encode_message(payload, self._framing_config)
        return [self._cipher.encrypt(chunk) for chunk in chunks]

    def decrypt_frame(self, ciphertext: bytes) -> bytes | None:
        plaintext = self._cipher.decrypt(ciphertext)
        return self._reassembler.feed(plaintext)


class NoiseEncryptedChannel:
    def __init__(
        self,
        transport: relay_domain.DataChannel,
        session: NoiseSession,
        *,
        handshake_message: bytes | None = None,
    ) -> None:
        self._transport = transport
        self._session = session
        self._handshake_message = handshake_message

    @property
    def handshake_hash(self) -> bytes:
        return self._session.handshake_hash()

    async def send_message(self, payload: bytes) -> None:
        if not self._session.handshake_finished:
            await self._transport.send_bytes(
                self._session.write_handshake_message(payload)
            )
            return
        encrypted_frames = self._session.encrypt_message(payload)
        for frame in encrypted_frames:
            await self._transport.send_bytes(frame)

    async def recv_message(self) -> bytes | None:
        if self._handshake_message is not None:
            message, self._handshake_message = self._handshake_message, None
            return message
        while (ciphertext := await self._transport.recv_bytes()) is not None:
            assembled = self._session.decrypt_frame(ciphertext)
            if assembled is not None:
                return assembled
        if self._session.has_pending_chunks:
            msg = "transport closed mid-message before final chunk"
            raise TruncatedMessageError(msg)
        return None

    async def close(self) -> None:
        await self._transport.close()


async def perform_responder_handshake(
    transport: relay_domain.DataChannel,
    cipher: NoiseCipherState,
    *,
    framing_config: FramingConfig = DEFAULT_FRAMING_CONFIG,
) -> NoiseEncryptedChannel:
    session = NoiseSession(cipher, framing_config)
    initial_message = await transport.recv_bytes()
    if initial_message is None:
        msg = "peer closed before sending Noise handshake message"
        raise NoiseHandshakeFailedError(msg)

    handshake_message = session.read_handshake_message(initial_message)
    return NoiseEncryptedChannel(
        transport, session, handshake_message=handshake_message
    )
