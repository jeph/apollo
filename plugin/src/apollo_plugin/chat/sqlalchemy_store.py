from __future__ import annotations

import contextlib
from typing import TYPE_CHECKING, cast

import sqlalchemy.exc
from sqlalchemy import orm as sa_orm
from sqlalchemy.dialects import sqlite as sa_sqlite

from apollo_plugin.chat import conversations
from apollo_plugin.chat import domain as chat_domain
from apollo_plugin.storage import sqlalchemy_db

if TYPE_CHECKING:
    import datetime as dt
    from collections.abc import Generator


class ConversationReadRow(sqlalchemy_db.ApolloSqlBase):
    __tablename__ = "conversation_reads"

    conversation_id: sa_orm.Mapped[str] = cast(
        "sa_orm.Mapped[str]",
        sa_orm.mapped_column(
            sqlalchemy.String(chat_domain.MAX_IDENTIFIER_LENGTH), primary_key=True
        ),
    )
    through_id: sa_orm.Mapped[int] = cast(
        "sa_orm.Mapped[int]", sa_orm.mapped_column(sqlalchemy.BigInteger)
    )


class _ConversationStorage:
    def __init__(self, engine: sqlalchemy.Engine) -> None:
        self._engine = engine

    @contextlib.contextmanager
    def _transaction(self) -> Generator[sqlalchemy.Connection, None, None]:
        try:
            with self._engine.begin() as connection:
                yield connection
        except sqlalchemy.exc.OperationalError as exc:
            msg = "Conversation storage unavailable"
            raise chat_domain.GatewayUnavailableError(msg) from exc


class SqlAlchemyConversationReadStore(_ConversationStorage):
    def list_reads(self) -> dict[str, int]:
        statement = sqlalchemy.select(
            ConversationReadRow.conversation_id, ConversationReadRow.through_id
        )
        with self._transaction() as connection:
            return dict(iter(connection.execute(statement)))

    def advance(
        self, conversation_id: str, through_id: int
    ) -> conversations.ConversationRead:
        statement = (
            sa_sqlite.insert(ConversationReadRow)
            .values(conversation_id=conversation_id, through_id=through_id)
            .on_conflict_do_update(
                index_elements=[ConversationReadRow.conversation_id],
                set_={"through_id": through_id},
                where=ConversationReadRow.through_id < through_id,
            )
            .returning(ConversationReadRow.through_id)
        )
        with self._transaction() as connection:
            if connection.scalar(statement) is not None:
                return conversations.ConversationRead(
                    conversation_id, through_id, advanced=True
                )
            current = connection.execute(
                sqlalchemy.select(ConversationReadRow.through_id).where(
                    ConversationReadRow.conversation_id == conversation_id
                )
            ).scalar_one()
            return conversations.ConversationRead(
                conversation_id, current, advanced=False
            )

    def delete(self, conversation_id: str) -> None:
        statement = sqlalchemy.delete(ConversationReadRow).where(
            ConversationReadRow.conversation_id == conversation_id
        )
        with self._transaction() as connection:
            connection.execute(statement)


class ConversationEmojiRow(sqlalchemy_db.ApolloSqlBase):
    __tablename__ = "conversation_emojis"

    conversation_id: sa_orm.Mapped[str] = cast(
        "sa_orm.Mapped[str]",
        sa_orm.mapped_column(
            sqlalchemy.String(chat_domain.MAX_IDENTIFIER_LENGTH), primary_key=True
        ),
    )
    emoji: sa_orm.Mapped[str | None] = cast(
        "sa_orm.Mapped[str | None]", sa_orm.mapped_column(sqlalchemy.Text)
    )


class SqlAlchemyConversationEmojiStore(_ConversationStorage):
    def list_emojis(self) -> dict[str, str]:
        statement = sqlalchemy.select(
            ConversationEmojiRow.conversation_id, ConversationEmojiRow.emoji
        ).where(ConversationEmojiRow.emoji.is_not(None))
        with self._transaction() as connection:
            return dict(iter(connection.execute(statement)))

    def claim(self, conversation_id: str) -> bool:
        statement = (
            sa_sqlite.insert(ConversationEmojiRow)
            .values(conversation_id=conversation_id)
            .on_conflict_do_nothing()
        )
        with self._transaction() as connection:
            return connection.execute(statement).rowcount == 1

    def save(self, conversation_id: str, emoji: str) -> bool:
        statement = (
            sqlalchemy.update(ConversationEmojiRow)
            .where(
                ConversationEmojiRow.conversation_id == conversation_id,
                ConversationEmojiRow.emoji.is_(None),
            )
            .values(emoji=emoji)
        )
        with self._transaction() as connection:
            return connection.execute(statement).rowcount == 1

    def delete(self, conversation_id: str) -> None:
        statement = sqlalchemy.delete(ConversationEmojiRow).where(
            ConversationEmojiRow.conversation_id == conversation_id
        )
        with self._transaction() as connection:
            connection.execute(statement)


class ClientMessageRow(sqlalchemy_db.ApolloSqlBase):
    __tablename__ = "client_messages"

    client_message_id: sa_orm.Mapped[str] = cast(
        "sa_orm.Mapped[str]",
        sa_orm.mapped_column(
            sqlalchemy.String(chat_domain.MAX_IDENTIFIER_LENGTH),
            primary_key=True,
        ),
    )
    conversation_id: sa_orm.Mapped[str] = cast(
        "sa_orm.Mapped[str]",
        sa_orm.mapped_column(
            sqlalchemy.String(chat_domain.MAX_IDENTIFIER_LENGTH),
            nullable=False,
            index=True,
        ),
    )
    created_at_ms: sa_orm.Mapped[int] = cast(
        "sa_orm.Mapped[int]",
        sa_orm.mapped_column(
            sqlalchemy.BigInteger,
            nullable=False,
            index=True,
        ),
    )


class SqlAlchemyClientMessageDedupStore:
    def __init__(self, engine: sqlalchemy.Engine) -> None:
        self._engine = engine
        sqlalchemy_db.initialize_schema(self._engine)

    def try_record(
        self,
        client_message_id: str,
        conversation_id: str,
        created_at: dt.datetime,
    ) -> bool:
        statement = (
            sa_sqlite.insert(ClientMessageRow)
            .values(
                client_message_id=client_message_id,
                conversation_id=conversation_id,
                created_at_ms=chat_domain.datetime_to_epoch_ms(created_at),
            )
            .on_conflict_do_nothing(index_elements=["client_message_id"])
        )
        with self._engine.begin() as connection:
            result = connection.execute(statement)
            return result.rowcount == 1

    def delete(self, client_message_id: str) -> None:
        statement = sqlalchemy.delete(ClientMessageRow).where(
            ClientMessageRow.client_message_id == client_message_id,
        )
        with self._engine.begin() as connection:
            connection.execute(statement)

    def prune_older_than(self, cutoff: dt.datetime) -> int:
        cutoff_ms = chat_domain.datetime_to_epoch_ms(cutoff)
        statement = sqlalchemy.delete(ClientMessageRow).where(
            ClientMessageRow.created_at_ms < cutoff_ms,
        )
        with self._engine.begin() as connection:
            result = connection.execute(statement)
            return int(result.rowcount or 0)

    def close(self) -> None:
        self._engine.dispose()
