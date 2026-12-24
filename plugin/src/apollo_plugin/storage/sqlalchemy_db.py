from __future__ import annotations

from typing import TYPE_CHECKING

import sqlalchemy
from sqlalchemy import event as sa_event
from sqlalchemy import orm as sa_orm

if TYPE_CHECKING:
    import pathlib
    import sqlite3

SCHEMA_VERSION = 5


class ApolloSqlBase(sa_orm.DeclarativeBase):
    pass


def _configure_sqlite_connection(
    dbapi_connection: sqlite3.Connection,
    _connection_record: object,
) -> None:
    cursor = dbapi_connection.cursor()
    try:
        cursor.execute("PRAGMA journal_mode=WAL")
        cursor.execute("PRAGMA foreign_keys=ON")
        cursor.execute("PRAGMA synchronous=NORMAL")
    finally:
        cursor.close()


def create_sqlite_engine(db_path: pathlib.Path) -> sqlalchemy.Engine:
    db_path.parent.mkdir(parents=True, exist_ok=True)
    engine = sqlalchemy.create_engine(
        f"sqlite+pysqlite:///{db_path}",
        connect_args={"check_same_thread": False},
    )
    sa_event.listen(engine, "connect", _configure_sqlite_connection)
    return engine


def initialize_schema(
    engine: sqlalchemy.Engine,
    *,
    schema_version: int = SCHEMA_VERSION,
) -> None:
    with engine.begin() as connection:
        connection.exec_driver_sql("BEGIN IMMEDIATE")
        current_version = connection.execute(
            sqlalchemy.text("PRAGMA user_version")
        ).scalar_one()
        existing_tables = sqlalchemy.inspect(connection).get_table_names()

        if existing_tables and current_version != schema_version:
            ApolloSqlBase.metadata.drop_all(connection)

        ApolloSqlBase.metadata.create_all(connection)
        connection.execute(sqlalchemy.text(f"PRAGMA user_version = {schema_version}"))
