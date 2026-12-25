from __future__ import annotations

import hashlib
import json

import pytest

from apollo_plugin.rpc import message_codec

_EVERY_BYTE = bytes(range(256))


class TestMessagesWithFileBytes:
    @pytest.mark.parametrize("field", ["params", "result"])
    @pytest.mark.parametrize(
        "data",
        [
            b"",
            b"\x00",
            b"\x00\x00tail",
            b'{"data":"\x00"}',
            _EVERY_BYTE * 1024,
            hashlib.shake_256(b"apollo").digest(256 * 1024),
        ],
        ids=["empty", "separator", "leading zeros", "json", "every byte", "random"],
    )
    def test_should_restore_the_exact_bytes_next_to_the_other_fields(
        self, field: str, data: bytes
    ) -> None:
        message: dict[str, object] = {
            "jsonrpc": "2.0",
            "id": 1,
            field: {"name": "東京\u0000\ud83d.bin", "data": data, "offset": 7},
        }

        assert message_codec.decode(message_codec.encode(message)) == message

    def test_should_carry_the_bytes_unencoded_after_the_json(self) -> None:
        encoded = message_codec.encode({"result": {"id": "f", "data": b"\xff\x00\xfe"}})

        assert encoded == b'{"result":{"id":"f"}}\x00\xff\x00\xfe'

    def test_should_leave_a_message_untouched_when_encoding_it(self) -> None:
        message: dict[str, object] = {"params": {"data": b"abc", "offset": 0}}

        message_codec.encode(message)

        assert message == {"params": {"data": b"abc", "offset": 0}}

    @pytest.mark.parametrize(
        "raw",
        [
            b"",
            b"\x00",
            b"\x00abc",
            b"[]\x00abc",
            b'"text"',
            b"1",
            b'{"id":1}\x00abc',
            b'{"params":[1]}\x00abc',
            b'{"params":{"offset":0}',
            b'{"params":{"offset":0}}abc',
            b"\xff\xfe",
        ],
    )
    def test_should_refuse_a_message_the_bytes_cannot_belong_to(
        self, raw: bytes
    ) -> None:
        with pytest.raises(ValueError, match=r".+"):
            message_codec.decode(raw)


class TestPlainMessages:
    def test_should_stay_ordinary_json(self) -> None:
        message: dict[str, object] = {
            "method": "message",
            "params": {"content": "a\u0000b 日本語 🚀 \ud83d", "data": "text"},
        }

        encoded = message_codec.encode(message)

        assert b"\x00" not in encoded
        assert json.loads(encoded) == message
        assert message_codec.decode(encoded) == message
