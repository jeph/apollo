from __future__ import annotations

from typing import TYPE_CHECKING, Annotated, TypeAlias

import sqlalchemy
from sqlalchemy import event as sa_event
from sqlalchemy import orm as sa_orm

if TYPE_CHECKING:
    import pathlib
    import sqlite3
    from collections.abc import Callable

SCHEMA_VERSION = 1

RowId: TypeAlias = Annotated[int, sa_orm.mapped_column(primary_key=True)]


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


def _start_ids_after(connection: sqlalchemy.Connection, row_id: int) -> None:
    """Paired devices remember the last IDs they read, even without this database."""
    for table in ApolloSqlBase.metadata.tables.values():
        if table.dialect_options["sqlite"]["autoincrement"]:
            connection.execute(
                sqlalchemy.text(
                    "INSERT INTO sqlite_sequence (name, seq) VALUES (:name, :row_id)"
                ),
                {"name": table.name, "row_id": row_id},
            )


def initialize_schema(
    engine: sqlalchemy.Engine,
    *,
    now_ms: Callable[[], int],
    schema_version: int = SCHEMA_VERSION,
) -> None:
    with engine.begin() as connection:
        connection.exec_driver_sql("BEGIN IMMEDIATE")
        current_version = connection.execute(
            sqlalchemy.text("PRAGMA user_version")
        ).scalar_one()
        is_outdated = current_version != schema_version

        if is_outdated:
            ApolloSqlBase.metadata.drop_all(connection)

        ApolloSqlBase.metadata.create_all(connection)

        if is_outdated:
            _start_ids_after(connection, now_ms())
            connection.execute(
                sqlalchemy.text(f"PRAGMA user_version = {schema_version}")
            )
