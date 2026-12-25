from __future__ import annotations

import asyncio
import hashlib
from typing import TYPE_CHECKING

import pytest

from apollo_plugin.chat import attachment_store, attachments
from apollo_plugin.storage import sqlalchemy_db

if TYPE_CHECKING:
    import pathlib
    from collections.abc import Iterator


@pytest.fixture
def store(
    tmp_path: pathlib.Path,
) -> Iterator[attachment_store.SqlAlchemyAttachmentStore]:
    engine = sqlalchemy_db.create_sqlite_engine(tmp_path / "attachments.db")
    try:
        sqlalchemy_db.initialize_schema(engine, now_ms=lambda: 0)
        ids = iter(("first", "second"))
        yield attachment_store.SqlAlchemyAttachmentStore(
            engine, id_factory=ids.__next__
        )
    finally:
        engine.dispose()


class TestSqlAlchemyAttachmentStore:
    def test_should_return_one_chunk_then_only_the_remaining_bytes(
        self, store: attachment_store.SqlAlchemyAttachmentStore
    ) -> None:
        chunk = b"x" * attachments.CHUNK_BYTES
        upload = attachments.Upload(
            "file.bin", "application/octet-stream", chunk + b"\x00\xff"
        )
        asyncio.run(store.append("chat", "message", (upload,)))

        first = asyncio.run(store.read("first", offset=0))
        last = asyncio.run(store.read("first", offset=attachments.CHUNK_BYTES))

        assert first == attachments.Chunk(chunk)
        assert last == attachments.Chunk(
            b"\x00\xff", hashlib.sha256(upload.data).hexdigest()
        )

    @pytest.mark.parametrize(("offset", "expected"), [(1, b"bc"), (3, b""), (4, b"")])
    def test_should_read_from_any_byte_offset_and_stop_at_end_of_file(
        self,
        store: attachment_store.SqlAlchemyAttachmentStore,
        offset: int,
        expected: bytes,
    ) -> None:
        upload = attachments.Upload("file.txt", "text/plain", b"abc")
        asyncio.run(store.append("chat", "message", (upload,)))

        assert asyncio.run(store.read("first", offset=offset)) == attachments.Chunk(
            expected, hashlib.sha256(b"abc").hexdigest()
        )

    def test_should_report_a_deleted_id_as_missing_after_another_upload(
        self, store: attachment_store.SqlAlchemyAttachmentStore
    ) -> None:
        upload = attachments.Upload("file.txt", "text/plain", b"old")
        asyncio.run(store.append("chat", "message", (upload,)))
        store.delete("chat", "message")
        replacement = attachments.Upload("other.txt", "text/plain", b"new")
        asyncio.run(store.append("chat", "other", (replacement,)))

        assert asyncio.run(store.read("first", offset=1)) is None
