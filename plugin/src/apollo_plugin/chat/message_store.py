from __future__ import annotations

import asyncio
import contextlib
import dataclasses
from typing import TYPE_CHECKING, cast

import pydantic
import sqlalchemy.exc
from sqlalchemy import orm as sa_orm

from apollo_plugin.chat import domain as chat_domain
from apollo_plugin.chat import history, talk
from apollo_plugin.storage import sqlalchemy_db

if TYPE_CHECKING:
    from collections.abc import Generator

_EVENT = pydantic.TypeAdapter(chat_domain.ChatMessageEvent)
_LINES = pydantic.TypeAdapter(tuple[talk.SpokenLine, ...])


class MessageRow(sqlalchemy_db.ApolloSqlBase):
    __tablename__ = "chat_messages"
    __table_args__ = (
        sqlalchemy.Index("chat_history", "conversation_id", "message_id"),
        {"sqlite_autoincrement": True},
    )

    message_id: sa_orm.Mapped[sqlalchemy_db.RowId]
    conversation_id: sa_orm.Mapped[str]
    payload: sa_orm.Mapped[bytes]

    def event(self) -> chat_domain.ChatMessageEvent:
        return dataclasses.replace(
            _EVENT.validate_json(self.payload), message_id=self.message_id
        )

    def message(self) -> history.HistoryMessage:
        event = _EVENT.validate_json(self.payload)
        return history.HistoryMessage(
            message_id=self.message_id,
            role=event.role,
            content=event.content,
            timestamp_ms=event.timestamp_ms,
            client_message_id=event.client_message_id,
            steps=event.steps or (),
            attachments=event.attachments,
            merged_client_message_ids=event.merged_client_message_ids,
            steering_lines=event.steering_lines,
            spoken_lines=event.spoken_lines,
            is_unfinished=event.is_unfinished,
        )


class ClientMessageRow(sqlalchemy_db.ApolloSqlBase):
    __tablename__ = "chat_client_messages"

    client_message_id: sa_orm.Mapped[str] = cast(
        "sa_orm.Mapped[str]", sa_orm.mapped_column(primary_key=True)
    )
    message_id: sa_orm.Mapped[int] = cast(
        "sa_orm.Mapped[int]",
        sa_orm.mapped_column(
            sqlalchemy.ForeignKey(MessageRow.message_id, ondelete="CASCADE"),
            index=True,
        ),
    )


class UntoldTalkRow(sqlalchemy_db.ApolloSqlBase):
    """What was said in a Live call that Hermes hasn't been told."""

    __tablename__ = "chat_untold_talk"

    talk_id: sa_orm.Mapped[sqlalchemy_db.RowId]
    conversation_id: sa_orm.Mapped[str] = cast(
        "sa_orm.Mapped[str]", sa_orm.mapped_column(index=True)
    )
    payload: sa_orm.Mapped[bytes]


class SqlAlchemyMessageStore:
    def __init__(self, engine: sqlalchemy.Engine) -> None:
        self._sessions = sa_orm.sessionmaker(engine)

    @contextlib.contextmanager
    def _transaction(self) -> Generator[sa_orm.Session, None, None]:
        try:
            with self._sessions.begin() as session:
                yield session
        except sqlalchemy.exc.SQLAlchemyError as exc:
            msg = "Chat message storage unavailable"
            raise chat_domain.GatewayUnavailableError(msg) from exc

    def save(self, event: chat_domain.ChatMessageEvent) -> chat_domain.ChatMessageEvent:
        client_ids = set(event.merged_client_message_ids)
        if event.client_message_id is not None:
            client_ids.add(event.client_message_id)
        with self._transaction() as session:
            if client_ids and not event.is_update:
                existing = _find_duplicate(session, event.conversation_id, client_ids)
                if existing is not None:
                    return existing.event()
            payload = _EVENT.dump_json(event, exclude={"message_id"})
            if event.is_update:
                message_id = _replace_message(session, event, payload)
            else:
                row = MessageRow(conversation_id=event.conversation_id, payload=payload)
                session.add(row)
                session.flush()
                message_id = row.message_id
            session.add_all(
                ClientMessageRow(client_message_id=key, message_id=message_id)
                for key in client_ids
            )
            return dataclasses.replace(event, message_id=message_id)

    def contains_client(self, client_message_id: str) -> bool:
        with self._transaction() as session:
            return session.get(ClientMessageRow, client_message_id) is not None

    def append_spoken_lines(
        self, conversation_id: str, lines: tuple[talk.SpokenLine, ...]
    ) -> talk.SpokenLinesEvent | None:
        latest = (
            sqlalchemy.select(MessageRow)
            .where(MessageRow.conversation_id == conversation_id)
            .order_by(MessageRow.message_id.desc())
            .limit(1)
        )
        with self._transaction() as session:
            row = session.scalar(latest)
            if row is None:
                return None
            event = row.event()
            all_lines = (*event.spoken_lines, *lines)
            row.payload = _EVENT.dump_json(
                dataclasses.replace(event, spoken_lines=all_lines),
                exclude={"message_id"},
            )
            return talk.SpokenLinesEvent(conversation_id, row.message_id, all_lines)

    def keep_untold_talk(
        self, conversation_id: str, lines: tuple[talk.SpokenLine, ...]
    ) -> None:
        payload = _LINES.dump_json(lines)
        with self._transaction() as session:
            session.add(UntoldTalkRow(conversation_id=conversation_id, payload=payload))

    def take_untold_talk(self, conversation_id: str) -> tuple[talk.SpokenLine, ...]:
        taken = (
            sqlalchemy.delete(UntoldTalkRow)
            .where(UntoldTalkRow.conversation_id == conversation_id)
            .returning(UntoldTalkRow.talk_id, UntoldTalkRow.payload)
        )
        with self._transaction() as session:
            rows = sorted(tuple(row) for row in session.execute(taken))
        return tuple(
            line for _, payload in rows for line in _LINES.validate_json(payload)
        )

    def latest(
        self, conversation_id: str | None = None
    ) -> dict[str, history.HistoryMessage]:
        query = sqlalchemy.select(MessageRow)
        if conversation_id is None:
            latest_ids = sqlalchemy.select(
                sqlalchemy.func.max(MessageRow.message_id)
            ).group_by(MessageRow.conversation_id)
            query = query.where(MessageRow.message_id.in_(latest_ids))
        else:
            query = (
                query.where(MessageRow.conversation_id == conversation_id)
                .order_by(MessageRow.message_id.desc())
                .limit(1)
            )
        with self._transaction() as session:
            return {
                row.conversation_id: row.message() for row in session.scalars(query)
            }

    def first(self, conversation_id: str) -> history.HistoryMessage | None:
        query = (
            sqlalchemy.select(MessageRow)
            .where(MessageRow.conversation_id == conversation_id)
            .order_by(MessageRow.message_id)
            .limit(1)
        )
        with self._transaction() as session:
            row = session.scalar(query)
            return None if row is None else row.message()

    def delete(self, conversation_id: str) -> None:
        with self._transaction() as session:
            session.execute(
                sqlalchemy.delete(MessageRow).where(
                    MessageRow.conversation_id == conversation_id
                )
            )
            session.execute(
                sqlalchemy.delete(UntoldTalkRow).where(
                    UntoldTalkRow.conversation_id == conversation_id
                )
            )

    async def read_conversation_history(
        self,
        conversation_id: str,
        *,
        after_id: int | None = None,
        before_id: int | None = None,
        limit: int | None = None,
    ) -> tuple[history.HistoryMessage, ...] | None:
        return await asyncio.to_thread(
            self._read_history, conversation_id, after_id, before_id, limit
        )

    def _read_history(
        self,
        conversation_id: str,
        after_id: int | None,
        before_id: int | None,
        limit: int | None,
    ) -> tuple[history.HistoryMessage, ...] | None:
        thread = sqlalchemy.select(MessageRow).where(
            MessageRow.conversation_id == conversation_id
        )
        if after_id is not None:
            query = thread.where(MessageRow.message_id > after_id).order_by(
                MessageRow.message_id
            )
        else:
            query = thread.order_by(MessageRow.message_id.desc())
            if before_id is not None:
                query = query.where(MessageRow.message_id < before_id)
        with self._transaction() as session:
            rows = session.scalars(query.limit(limit)).all()
            if not rows:
                if after_id is None and before_id is None:
                    return None
                exists = session.execute(
                    sqlalchemy.select(thread.exists())
                ).scalar_one()
                return () if exists else None
            ordered = rows if after_id is not None else reversed(rows)
            return tuple(row.message() for row in ordered)


def _find_duplicate(
    session: sa_orm.Session, conversation_id: str, client_ids: set[str]
) -> MessageRow | None:
    session.connection().exec_driver_sql("BEGIN IMMEDIATE")
    query = (
        sqlalchemy.select(MessageRow)
        .join(ClientMessageRow)
        .where(ClientMessageRow.client_message_id.in_(client_ids))
    )
    existing = session.scalars(query).unique().one_or_none()
    if existing is not None and existing.conversation_id != conversation_id:
        msg = "Client message belongs to another conversation"
        raise chat_domain.InvalidChatParamsError(msg)
    return existing


def _replace_message(
    session: sa_orm.Session, event: chat_domain.ChatMessageEvent, payload: bytes
) -> int:
    message_id = session.scalar(
        sqlalchemy.update(MessageRow)
        .where(
            MessageRow.message_id == event.message_id,
            MessageRow.conversation_id == event.conversation_id,
        )
        .values(payload=payload)
        .returning(MessageRow.message_id)
    )
    if message_id is None:
        msg = "Message not found in conversation"
        raise chat_domain.InvalidChatParamsError(msg)
    session.execute(
        sqlalchemy.delete(ClientMessageRow).where(
            ClientMessageRow.message_id == message_id
        )
    )
    return message_id
