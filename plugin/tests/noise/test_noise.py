from __future__ import annotations

import asyncio
import hashlib
import json
import pathlib
import zlib

import pytest

from apollo_plugin.credentials import crypto_adapter
from apollo_plugin.noise import (
    compression_dictionary,
    domain,
    noiseprotocol_adapter,
)
from apollo_plugin.rpc import domain as rpc_domain

VECTOR_PATH = pathlib.Path(__file__).with_name("cacophony_nkpsk0.json")


class PairedMemoryChannel:
    def __init__(
        self,
        inbound: asyncio.Queue[bytes | None],
        outbound: asyncio.Queue[bytes | None],
    ) -> None:
        self._inbound = inbound
        self._outbound = outbound
        self.sent_frames: list[bytes] = []

    async def recv_bytes(self) -> bytes | None:
        return await self._inbound.get()

    async def send_bytes(self, payload: bytes) -> None:
        self.sent_frames.append(payload)
        await self._outbound.put(payload)

    async def close(self) -> None:
        await self._outbound.put(None)


def make_channel_pair() -> tuple[PairedMemoryChannel, PairedMemoryChannel]:
    a_to_b: asyncio.Queue[bytes | None] = asyncio.Queue()
    b_to_a: asyncio.Queue[bytes | None] = asyncio.Queue()
    return PairedMemoryChannel(b_to_a, a_to_b), PairedMemoryChannel(a_to_b, b_to_a)


def make_completed_sessions(
    *,
    framing_config: domain.FramingConfig = domain.DEFAULT_FRAMING_CONFIG,
) -> tuple[domain.NoiseSession, domain.NoiseSession]:
    keypair = crypto_adapter.X25519KeyPairGenerator().generate()
    psk = bytes([0x42] * 32)
    factory = noiseprotocol_adapter.NoiseProtocolCipherFactory()

    initiator = domain.NoiseSession(
        factory.create(
            domain.NoiseHandshakeConfig(
                role=domain.NoiseRole.INITIATOR,
                psk=psk,
                remote_static_public_key=keypair.public_key,
            )
        ),
        framing_config,
    )
    responder = domain.NoiseSession(
        factory.create(
            domain.NoiseHandshakeConfig(
                role=domain.NoiseRole.RESPONDER,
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


class TestCacophonyVector:
    def test_should_match_published_cacophony_nkpsk0_vector_byte_for_byte(
        self,
    ) -> None:
        vector = json.loads(VECTOR_PATH.read_text(encoding="utf-8"))
        factory = noiseprotocol_adapter.NoiseProtocolCipherFactory()

        with pytest.warns(UserWarning, match="ephemeral keypairs is already set"):
            initiator = factory.create(
                domain.NoiseHandshakeConfig(
                    role=domain.NoiseRole.INITIATOR,
                    psk=bytes.fromhex(vector["init_psks"][0]),
                    remote_static_public_key=bytes.fromhex(
                        vector["init_remote_static"]
                    ),
                    prologue=bytes.fromhex(vector["init_prologue"]),
                    ephemeral_private_key=bytes.fromhex(vector["init_ephemeral"]),
                )
            )
        with pytest.warns(UserWarning, match="ephemeral keypairs is already set"):
            responder = factory.create(
                domain.NoiseHandshakeConfig(
                    role=domain.NoiseRole.RESPONDER,
                    psk=bytes.fromhex(vector["resp_psks"][0]),
                    local_static_private_key=bytes.fromhex(vector["resp_static"]),
                    prologue=bytes.fromhex(vector["resp_prologue"]),
                    ephemeral_private_key=bytes.fromhex(vector["resp_ephemeral"]),
                )
            )

        messages = vector["messages"]

        hs1_payload = bytes.fromhex(messages[0]["payload"])
        hs1_expected = bytes.fromhex(messages[0]["ciphertext"])
        hs1_wire = initiator.write_handshake_message(hs1_payload)
        assert hs1_wire == hs1_expected
        assert responder.read_handshake_message(hs1_wire) == hs1_payload

        hs2_payload = bytes.fromhex(messages[1]["payload"])
        hs2_expected = bytes.fromhex(messages[1]["ciphertext"])
        hs2_wire = responder.write_handshake_message(hs2_payload)
        assert hs2_wire == hs2_expected
        assert initiator.read_handshake_message(hs2_wire) == hs2_payload

        expected_hash = bytes.fromhex(vector["handshake_hash"])
        assert initiator.handshake_finished is True
        assert responder.handshake_finished is True
        assert initiator.handshake_hash() == expected_hash
        assert responder.handshake_hash() == expected_hash

        for index, message in enumerate(messages[2:]):
            payload = bytes.fromhex(message["payload"])
            expected_ct = bytes.fromhex(message["ciphertext"])
            sender, receiver = (
                (initiator, responder) if index % 2 == 0 else (responder, initiator)
            )
            ciphertext = sender.encrypt(payload)
            assert ciphertext == expected_ct
            assert receiver.decrypt(ciphertext) == payload


class TestNoiseRefusals:
    def test_should_refuse_handshake_with_wrong_psk(self) -> None:
        keypair = crypto_adapter.X25519KeyPairGenerator().generate()
        factory = noiseprotocol_adapter.NoiseProtocolCipherFactory()
        initiator = factory.create(
            domain.NoiseHandshakeConfig(
                role=domain.NoiseRole.INITIATOR,
                psk=bytes([0x11] * 32),
                remote_static_public_key=keypair.public_key,
            )
        )
        responder = factory.create(
            domain.NoiseHandshakeConfig(
                role=domain.NoiseRole.RESPONDER,
                psk=bytes([0x22] * 32),
                local_static_private_key=keypair.private_key,
            )
        )

        msg1 = initiator.write_handshake_message(b"")

        with pytest.raises(domain.NoiseHandshakeFailedError):
            responder.read_handshake_message(msg1)

    def test_should_refuse_handshake_with_wrong_responder_static_key(self) -> None:
        generator = crypto_adapter.X25519KeyPairGenerator()
        real_keypair = generator.generate()
        wrong_keypair = generator.generate()
        psk = bytes([0x33] * 32)
        factory = noiseprotocol_adapter.NoiseProtocolCipherFactory()

        initiator = factory.create(
            domain.NoiseHandshakeConfig(
                role=domain.NoiseRole.INITIATOR,
                psk=psk,
                remote_static_public_key=wrong_keypair.public_key,
            )
        )
        responder = factory.create(
            domain.NoiseHandshakeConfig(
                role=domain.NoiseRole.RESPONDER,
                psk=psk,
                local_static_private_key=real_keypair.private_key,
            )
        )

        msg1 = initiator.write_handshake_message(b"")

        with pytest.raises(domain.NoiseHandshakeFailedError):
            responder.read_handshake_message(msg1)

    def test_should_refuse_handshake_with_mismatched_prologue(self) -> None:
        keypair = crypto_adapter.X25519KeyPairGenerator().generate()
        psk = bytes([0x44] * 32)
        factory = noiseprotocol_adapter.NoiseProtocolCipherFactory()

        initiator = factory.create(
            domain.NoiseHandshakeConfig(
                role=domain.NoiseRole.INITIATOR,
                psk=psk,
                remote_static_public_key=keypair.public_key,
                prologue=b"prologue-a",
            )
        )
        responder = factory.create(
            domain.NoiseHandshakeConfig(
                role=domain.NoiseRole.RESPONDER,
                psk=psk,
                local_static_private_key=keypair.private_key,
                prologue=b"prologue-b",
            )
        )

        msg1 = initiator.write_handshake_message(b"")

        with pytest.raises(domain.NoiseHandshakeFailedError):
            responder.read_handshake_message(msg1)

    def test_should_refuse_tampered_transport_ciphertext(self) -> None:
        initiator, responder = make_completed_sessions()
        frames = initiator.encrypt_message(b"authentic payload")
        tampered = bytearray(frames[0])
        tampered[0] ^= 0x01

        with pytest.raises(domain.NoiseAuthenticationError):
            responder.decrypt_frame(bytes(tampered))

    def test_should_refuse_replayed_or_reordered_transport_frames(self) -> None:
        initiator, responder = make_completed_sessions()
        first = initiator.encrypt_message(b"first")[0]
        second = initiator.encrypt_message(b"second")[0]

        assert responder.decrypt_frame(first) == b"first"
        with pytest.raises(domain.NoiseAuthenticationError):
            responder.decrypt_frame(first)
        assert responder.decrypt_frame(second) == b"second"

    def test_should_refuse_transport_operations_before_handshake_finishes(self) -> None:
        keypair = crypto_adapter.X25519KeyPairGenerator().generate()
        factory = noiseprotocol_adapter.NoiseProtocolCipherFactory()
        session = domain.NoiseSession(
            factory.create(
                domain.NoiseHandshakeConfig(
                    role=domain.NoiseRole.RESPONDER,
                    psk=bytes([0x55] * 32),
                    local_static_private_key=keypair.private_key,
                )
            )
        )

        with pytest.raises(domain.NoiseStateError):
            session.encrypt_message(b"too early")
        with pytest.raises(domain.NoiseStateError):
            session.decrypt_frame(b"0" * 32)
        with pytest.raises(domain.NoiseStateError):
            session.handshake_hash()


class TestFramingAndChunking:
    @pytest.mark.parametrize(
        ("payload_size", "expected_frame_count"),
        [
            (0, 1),
            (1, 1),
            (domain.MAX_CHUNK_PAYLOAD_BYTES, 1),
            (domain.MAX_CHUNK_PAYLOAD_BYTES + 1, 2),
            (domain.MAX_CHUNK_PAYLOAD_BYTES * 3 + 77, 4),
        ],
    )
    def test_should_chunk_encrypt_and_reassemble_across_noise_size_boundaries(
        self,
        payload_size: int,
        expected_frame_count: int,
    ) -> None:
        initiator, responder = make_completed_sessions()
        payload = hashlib.shake_256(b"apollo").digest(payload_size)

        encrypted_frames = initiator.encrypt_message(payload)

        assert len(encrypted_frames) == expected_frame_count
        for frame in encrypted_frames:
            assert len(frame) <= domain.NOISE_MAX_MESSAGE_BYTES

        assembled: bytes | None = None
        for index, frame in enumerate(encrypted_frames):
            result = responder.decrypt_frame(frame)
            if index < expected_frame_count - 1:
                assert result is None
                assert responder.has_pending_chunks is True
            else:
                assembled = result

        assert assembled == payload
        assert responder.has_pending_chunks is False

    @pytest.mark.parametrize(
        "bad_frame",
        [
            b"",
            b"\x03abc",
            b"\xff",
            bytes([domain.FRAME_FLAG_MORE]),
        ],
    )
    def test_should_reject_invalid_chunk_frames(self, bad_frame: bytes) -> None:
        reassembler = domain.FrameReassembler()

        with pytest.raises(domain.InvalidFrameError):
            reassembler.feed(bad_frame)
        assert reassembler.has_pending is False

    def test_should_reject_messages_exceeding_maximum_size_on_encode_and_decode(
        self,
    ) -> None:
        config = domain.FramingConfig(max_chunk_payload_bytes=16, max_message_bytes=32)

        with pytest.raises(domain.MessageTooLargeError):
            domain.encode_chunks(b"x" * 33, config)

        reassembler = domain.FrameReassembler(config)
        assert reassembler.feed(bytes([domain.FRAME_FLAG_MORE]) + b"a" * 16) is None
        assert reassembler.feed(bytes([domain.FRAME_FLAG_MORE]) + b"b" * 16) is None
        with pytest.raises(domain.MessageTooLargeError):
            reassembler.feed(bytes([domain.FRAME_FLAG_FINAL]) + b"c")
        assert reassembler.has_pending is False


def _flip_last_bit(data: bytes) -> bytes:
    return data[:-1] + bytes([data[-1] ^ 1])


def _compress_with(dictionary: bytes, message: bytes) -> bytes:
    compressor = zlib.compressobj(zdict=dictionary)
    return compressor.compress(message) + compressor.flush()


class TestMessageCompression:
    def test_should_shrink_repetitive_text_and_restore_it_exactly(self) -> None:
        initiator, responder = make_completed_sessions()
        message = ("🚀 chat history — 日本語 & café\n" * 9_000).encode()

        frames = initiator.encrypt_message(message)

        assert len(message) > domain.NOISE_MAX_MESSAGE_BYTES * 5
        assert len(frames) == 1
        assert len(frames[0]) < len(message) // 50
        assert responder.decrypt_frame(frames[0]) == message

    def test_should_restore_compressed_messages_split_across_frames(self) -> None:
        message = hashlib.shake_256(b"apollo").hexdigest(200_000).encode()

        frames = domain.encode_message(message)

        reassembler = domain.FrameReassembler()
        assert [frame[0] for frame in frames] == [
            domain.FRAME_FLAG_MORE,
            domain.FRAME_FLAG_MORE,
            domain.FRAME_FLAG_MORE,
            domain.FRAME_FLAG_FINAL_COMPRESSED,
        ]
        assert [reassembler.feed(frame) for frame in frames] == [
            None,
            None,
            None,
            message,
        ]

    @pytest.mark.parametrize(
        "message",
        [
            b"",
            b"{",
            hashlib.shake_256(b"apollo").digest(4_096),
        ],
        ids=["empty", "one byte", "incompressible"],
    )
    def test_should_send_messages_unchanged_when_compression_cannot_help(
        self, message: bytes
    ) -> None:
        assert domain.encode_message(message) == [
            bytes([domain.FRAME_FLAG_FINAL]) + message
        ]

    def test_should_shrink_a_short_streaming_update_to_about_half_its_size(
        self,
    ) -> None:
        update = (
            b'{"jsonrpc":"2.0","method":"delta","params":{'
            b'"conversation_id":"20260311_142530_a1b2c3d4",'
            b'"delta":"Three flights to Lisbon would work",'
            b'"reset":false}}'
        )

        (frame,) = domain.encode_message(update)

        assert len(frame) < len(update) * 0.55
        assert domain.FrameReassembler().feed(frame) == update

    def test_should_keep_the_dictionary_of_a_protocol_version_unchanged(self) -> None:
        checksum = zlib.adler32(compression_dictionary.DICTIONARY)

        assert (rpc_domain.PROTOCOL_VERSION, checksum) == (1, 3472725945), (
            "Changing the dictionary needs a new protocol version"
        )

    def test_should_accept_a_message_that_expands_to_the_exact_limit(self) -> None:
        config = domain.FramingConfig(
            max_chunk_payload_bytes=1_024, max_message_bytes=100_000
        )
        message = bytes(100_000)

        (frame,) = domain.encode_message(message, config)

        assert domain.FrameReassembler(config).feed(frame) == message

    def test_should_reject_a_message_that_expands_past_the_limit(self) -> None:
        reassembler = domain.FrameReassembler(
            domain.FramingConfig(
                max_chunk_payload_bytes=1_024, max_message_bytes=100_000
            )
        )
        bomb = domain.compress(bytes(100_001))

        with pytest.raises(domain.MessageTooLargeError):
            reassembler.feed(bytes([domain.FRAME_FLAG_FINAL_COMPRESSED]) + bomb)
        assert reassembler.has_pending is False

    @pytest.mark.parametrize(
        "damaged",
        [
            b"",
            b"\xff\xff",
            domain.compress(b"history " * 1_000)[:-4],
            domain.compress(b"history " * 1_000) + b"extra",
            _flip_last_bit(domain.compress(b"history " * 1_000)),
            _compress_with(b"another dictionary", b"history " * 1_000),
        ],
        ids=[
            "empty",
            "corrupt",
            "truncated",
            "trailing",
            "wrong checksum",
            "other dictionary",
        ],
    )
    def test_should_reject_damaged_compressed_messages(self, damaged: bytes) -> None:
        reassembler = domain.FrameReassembler()

        with pytest.raises(domain.InvalidFrameError):
            reassembler.feed(bytes([domain.FRAME_FLAG_FINAL_COMPRESSED]) + damaged)


async def _open_encrypted_channel_pair(
    *,
    initial_payload: bytes = b"client-hello",
) -> tuple[
    domain.NoiseEncryptedChannel,
    domain.NoiseEncryptedChannel,
    PairedMemoryChannel,
    bytes,
]:
    keypair = crypto_adapter.X25519KeyPairGenerator().generate()
    psk = bytes([0x77] * 32)
    factory = noiseprotocol_adapter.NoiseProtocolCipherFactory()
    init_transport, resp_transport = make_channel_pair()

    init_cipher = factory.create(
        domain.NoiseHandshakeConfig(
            role=domain.NoiseRole.INITIATOR,
            psk=psk,
            remote_static_public_key=keypair.public_key,
        )
    )
    resp_cipher = factory.create(
        domain.NoiseHandshakeConfig(
            role=domain.NoiseRole.RESPONDER,
            psk=psk,
            local_static_private_key=keypair.private_key,
        )
    )

    async def _respond() -> domain.NoiseEncryptedChannel:
        channel = await domain.perform_responder_handshake(resp_transport, resp_cipher)
        message = await channel.recv_message()
        assert message is not None
        await channel.send_message(b"re: " + message)
        return channel

    (init_ch, init_rx_hs), resp_ch = await asyncio.gather(
        domain.perform_initiator_handshake(
            init_transport,
            init_cipher,
            initial_payload=initial_payload,
        ),
        _respond(),
    )
    return init_ch, resp_ch, init_transport, init_rx_hs


class TestNoiseEncryptedChannel:
    @pytest.mark.parametrize("message", [b"client-hello", b""], ids=["text", "empty"])
    def test_should_answer_a_message_sent_with_the_handshake_in_its_reply(
        self, message: bytes
    ) -> None:
        async def _scenario() -> None:
            (
                init_ch,
                resp_ch,
                _,
                handshake_reply,
            ) = await _open_encrypted_channel_pair(initial_payload=message)

            assert handshake_reply == b"re: " + message
            assert init_ch.handshake_hash == resp_ch.handshake_hash
            await init_ch.send_message(b"next")
            assert await resp_ch.recv_message() == b"next"

        asyncio.run(asyncio.wait_for(_scenario(), timeout=5))

    def test_should_chunk_and_reassemble_large_unicode_payloads_over_channel(
        self,
    ) -> None:
        async def _scenario() -> None:
            (
                init_ch,
                resp_ch,
                init_transport,
                _,
            ) = await _open_encrypted_channel_pair()
            large_unicode_payload = (
                "🚀 Apollo history entry — 日本語 & café\n" * 5_000
            ).encode()
            assert len(large_unicode_payload) > domain.NOISE_MAX_MESSAGE_BYTES * 3

            await init_ch.send_message(large_unicode_payload)
            received = await resp_ch.recv_message()

            assert received == large_unicode_payload
            assert all(
                len(frame) <= domain.NOISE_MAX_MESSAGE_BYTES
                for frame in init_transport.sent_frames
            )

        asyncio.run(_scenario())

    def test_should_round_trip_empty_message_and_return_none_on_clean_close(
        self,
    ) -> None:
        async def _scenario() -> None:
            init_ch, resp_ch, _, _ = await _open_encrypted_channel_pair()

            await resp_ch.send_message(b"")
            assert await init_ch.recv_message() == b""

            await init_ch.close()
            assert await resp_ch.recv_message() is None

        asyncio.run(_scenario())

    def test_should_raise_truncated_message_error_when_peer_closes_mid_chunk(
        self,
    ) -> None:
        async def _scenario() -> None:
            initiator, responder = make_completed_sessions(
                framing_config=domain.FramingConfig(
                    max_chunk_payload_bytes=8,
                    max_message_bytes=64,
                )
            )
            init_transport, resp_transport = make_channel_pair()
            resp_channel = domain.NoiseEncryptedChannel(resp_transport, responder)

            encrypted_frames = initiator.encrypt_message(b"0123456789abcdef")
            assert len(encrypted_frames) == 2

            await init_transport.send_bytes(encrypted_frames[0])
            await init_transport.close()

            with pytest.raises(domain.TruncatedMessageError):
                await resp_channel.recv_message()

        asyncio.run(_scenario())
