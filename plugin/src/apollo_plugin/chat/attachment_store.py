from __future__ import annotations

import asyncio
import contextlib
import hashlib
import sqlite3
from typing import TYPE_CHECKING, cast

import sqlalchemy.exc
from sqlalchemy import orm as sa_orm

from apollo_plugin.chat import attachments
from apollo_plugin.chat import domain as chat_domain
from apollo_plugin.storage import sqlalchemy_db

if TYPE_CHECKING:
    from collections.abc import Callable, Generator


class AttachmentRow(sqlalchemy_db.ApolloSqlBase):
    __tablename__ = "attachments"
    __table_args__ = (
        sqlalchemy.Index("attachment_message", "conversation_id", "message_key"),
    )

    row_id: sa_orm.Mapped[int] = cast(
        "sa_orm.Mapped[int]", sa_orm.mapped_column(primary_key=True)
    )
    attachment_id: sa_orm.Mapped[str] = cast(
        "sa_orm.Mapped[str]", sa_orm.mapped_column(unique=True)
    )
    conversation_id: sa_orm.Mapped[str]
    message_key: sa_orm.Mapped[str]
    caption: sa_orm.Mapped[str | None]
    name: sa_orm.Mapped[str]
    mime_type: sa_orm.Mapped[str]
    size_bytes: sa_orm.Mapped[int]
    inline_image: sa_orm.Mapped[bool]
    data: sa_orm.Mapped[bytes] = cast(
        "sa_orm.Mapped[bytes]", sa_orm.mapped_column(deferred=True)
    )


def _load_messages(
    session: sa_orm.Session, conversation_id: str, key: str | None = None
) -> dict[str, attachments.Message]:
    query = sqlalchemy.select(AttachmentRow).where(
        AttachmentRow.conversation_id == conversation_id
    )
    if key is not None:
        query = query.where(AttachmentRow.message_key == key)
    messages: dict[str, attachments.Message] = {}
    for row in session.scalars(query.order_by(AttachmentRow.row_id)):
        existing = messages.get(row.message_key)
        item = attachments.Attachment(
            row.attachment_id,
            row.name,
            row.mime_type,
            row.size_bytes,
            inline_image=row.inline_image,
        )
        messages[row.message_key] = attachments.Message(
            text=existing.text if existing else (row.caption or ""),
            attachments=(*existing.attachments, item) if existing else (item,),
        )
    return messages


def _sha256(blob: sqlite3.Blob) -> str:
    digest = hashlib.sha256()
    blob.seek(0)
    while data := blob.read(attachments.CHUNK_BYTES):
        digest.update(data)
    return digest.hexdigest()


class SqlAlchemyAttachmentStore:
    def __init__(
        self, engine: sqlalchemy.Engine, *, id_factory: Callable[[], str]
    ) -> None:
        self._sessions = sa_orm.sessionmaker(engine)
        self._id_factory = id_factory

    @contextlib.contextmanager
    def _transaction(self) -> Generator[sa_orm.Session, None, None]:
        try:
            with self._sessions.begin() as session:
                yield session
        except (sqlalchemy.exc.SQLAlchemyError, sqlite3.Error) as exc:
            msg = "Attachment storage unavailable"
            raise chat_domain.GatewayUnavailableError(msg) from exc

    async def append(
        self,
        conversation_id: str,
        key: str | None,
        text: str,
        uploads: tuple[attachments.Upload, ...],
    ) -> attachments.Message:
        task = asyncio.create_task(
            asyncio.to_thread(self._append, conversation_id, key, text, uploads)
        )
        try:
            return await asyncio.shield(task)
        except asyncio.CancelledError:
            saved = await task
            ids = [item.id for item in saved.attachments[-len(uploads) :]]
            with self._transaction() as session:
                session.execute(
                    sqlalchemy.delete(AttachmentRow).where(
                        AttachmentRow.attachment_id.in_(ids)
                    )
                )
            raise

    def _append(
        self,
        conversation_id: str,
        key: str | None,
        text: str,
        uploads: tuple[attachments.Upload, ...],
    ) -> attachments.Message:
        with self._transaction() as session:
            session.execute(sqlalchemy.text("BEGIN IMMEDIATE"))
            previous = (
                _load_messages(session, conversation_id, key).get(key)
                if key is not None
                else None
            )
            existing = previous.attachments if previous else ()
            if not attachments.fits_message(uploads, existing):
                msg = "Invalid attachment or message attachment limit exceeded"
                raise chat_domain.InvalidChatParamsError(msg)
            items = list(existing)
            for upload in uploads:
                item = attachments.Attachment(
                    self._id_factory(),
                    upload.name,
                    upload.mime_type,
                    len(upload.data),
                    inline_image=upload.inline_image,
                )
                if key is None:
                    key = attachments.assistant_key(item.id)
                session.add(
                    AttachmentRow(
                        attachment_id=item.id,
                        conversation_id=conversation_id,
                        message_key=key,
                        caption=None if items else text,
                        name=item.name,
                        mime_type=item.mime_type,
                        size_bytes=item.size_bytes,
                        inline_image=item.inline_image,
                        data=upload.data,
                    )
                )
                items.append(item)
            return attachments.Message(
                text=previous.text if previous else text, attachments=tuple(items)
            )

    def lookup(self, conversation_id: str, key: str) -> attachments.Message | None:
        with self._transaction() as session:
            return _load_messages(session, conversation_id, key).get(key)

    async def read(self, attachment_id: str, offset: int) -> attachments.Chunk | None:
        return await asyncio.to_thread(self._read, attachment_id, offset)

    def _read(self, attachment_id: str, offset: int) -> attachments.Chunk | None:
        with self._transaction() as session:
            session.execute(sqlalchemy.text("BEGIN"))
            row_id = session.scalar(
                sqlalchemy.select(AttachmentRow.row_id).where(
                    AttachmentRow.attachment_id == attachment_id
                )
            )
            if row_id is None:
                return None
            connection = cast(
                "sqlite3.Connection", session.connection().connection.driver_connection
            )
            with connection.blobopen(
                AttachmentRow.__tablename__, "data", row_id, readonly=True
            ) as blob:
                blob.seek(min(offset, len(blob)))
                data = blob.read(attachments.CHUNK_BYTES)
                if blob.tell() < len(blob):
                    return attachments.Chunk(data)
                return attachments.Chunk(data, _sha256(blob))

    def delete(self, conversation_id: str, key: str | None = None) -> None:
        statement = sqlalchemy.delete(AttachmentRow).where(
            AttachmentRow.conversation_id == conversation_id
        )
        if key is not None:
            statement = statement.where(AttachmentRow.message_key == key)
        with self._transaction() as session:
            session.execute(statement)
