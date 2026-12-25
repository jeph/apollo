from __future__ import annotations

import hashlib
from typing import TYPE_CHECKING

import pytest

from apollo_plugin.chat import attachment_store, attachments

if TYPE_CHECKING:
    import sqlalchemy


@pytest.fixture
def store(engine: sqlalchemy.Engine) -> attachment_store.SqlAlchemyAttachmentStore:
    ids = iter(("first", "second"))
    return attachment_store.SqlAlchemyAttachmentStore(engine, id_factory=ids.__next__)


class TestSqlAlchemyAttachmentStore:
    async def test_should_return_one_chunk_then_only_the_remaining_bytes(
        self, store: attachment_store.SqlAlchemyAttachmentStore
    ) -> None:
        chunk = b"x" * attachments.CHUNK_BYTES
        upload = attachments.Upload(
            "file.bin", "application/octet-stream", chunk + b"\x00\xff"
        )
        await store.append("chat", "message", (upload,))

        first = await store.read("first", offset=0)
        last = await store.read("first", offset=attachments.CHUNK_BYTES)

        assert first == attachments.Chunk(chunk)
        assert last == attachments.Chunk(
            b"\x00\xff", hashlib.sha256(upload.data).hexdigest()
        )

    @pytest.mark.parametrize(("offset", "expected"), [(1, b"bc"), (3, b""), (4, b"")])
    async def test_should_read_from_any_byte_offset_and_stop_at_end_of_file(
        self,
        store: attachment_store.SqlAlchemyAttachmentStore,
        offset: int,
        expected: bytes,
    ) -> None:
        upload = attachments.Upload("file.txt", "text/plain", b"abc")
        await store.append("chat", "message", (upload,))

        assert await store.read("first", offset=offset) == attachments.Chunk(
            expected, hashlib.sha256(b"abc").hexdigest()
        )

    async def test_should_report_a_deleted_id_as_missing_after_another_upload(
        self, store: attachment_store.SqlAlchemyAttachmentStore
    ) -> None:
        upload = attachments.Upload("file.txt", "text/plain", b"old")
        await store.append("chat", "message", (upload,))
        store.delete("chat", "message")
        replacement = attachments.Upload("other.txt", "text/plain", b"new")
        await store.append("chat", "other", (replacement,))

        assert await store.read("first", offset=1) is None
