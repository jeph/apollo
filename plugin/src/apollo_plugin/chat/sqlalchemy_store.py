from __future__ import annotations

from typing import TYPE_CHECKING, cast

import sqlalchemy
from sqlalchemy import orm as sa_orm
from sqlalchemy.dialects import sqlite as sa_sqlite

from apollo_plugin.chat import domain as chat_domain
from apollo_plugin.storage import sqlalchemy_db

if TYPE_CHECKING:
    import datetime as dt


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
