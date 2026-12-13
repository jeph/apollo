from __future__ import annotations

from typing import TYPE_CHECKING

import sqlalchemy
from sqlalchemy import event as sa_event
from sqlalchemy import orm as sa_orm

if TYPE_CHECKING:
    import pathlib

SCHEMA_VERSION = 4


class ApolloSqlBase(sa_orm.DeclarativeBase):
    pass


def _configure_sqlite_connection(
    dbapi_connection: object,
    _connection_record: object,
) -> None:
    cursor_fn = getattr(dbapi_connection, "cursor", None)
    if not callable(cursor_fn):
        return
    cursor = cursor_fn()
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
        row = connection.execute(sqlalchemy.text("PRAGMA user_version")).first()
        current_version = int(row[0]) if row is not None else 0
        existing_tables = sqlalchemy.inspect(connection).get_table_names()

        if existing_tables and current_version != schema_version:
            ApolloSqlBase.metadata.drop_all(connection)

        ApolloSqlBase.metadata.create_all(connection)
        connection.execute(sqlalchemy.text(f"PRAGMA user_version = {schema_version}"))
