from __future__ import annotations

from typing import TYPE_CHECKING

import sqlalchemy

from apollo_plugin.chat import sqlalchemy_store
from apollo_plugin.storage import sqlalchemy_db

if TYPE_CHECKING:
    import pathlib


class TestSqlAlchemyDb:
    def test_should_create_sqlite_database_with_wal_mode_and_schema_version(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        db_path = tmp_path / "nested" / "apollo.db"
        engine = sqlalchemy_db.create_sqlite_engine(db_path)
        try:
            sqlalchemy_db.initialize_schema(engine)

            assert db_path.is_file()
            with engine.connect() as connection:
                journal_mode = connection.execute(
                    sqlalchemy.text("PRAGMA journal_mode"),
                ).scalar_one()
                user_version = connection.execute(
                    sqlalchemy.text("PRAGMA user_version"),
                ).scalar_one()
                tables = set(sqlalchemy.inspect(connection).get_table_names())

            assert str(journal_mode).lower() == "wal"
            assert int(user_version) == sqlalchemy_db.SCHEMA_VERSION
            assert sqlalchemy_store.ClientMessageRow.__tablename__ in tables
        finally:
            engine.dispose()

    def test_should_drop_and_recreate_tables_when_alpha_schema_version_changes(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        db_path = tmp_path / "apollo.db"
        engine = sqlalchemy_db.create_sqlite_engine(db_path)
        try:
            sqlalchemy_db.initialize_schema(engine, schema_version=1)
            with engine.begin() as connection:
                connection.execute(
                    sqlalchemy.insert(sqlalchemy_store.ClientMessageRow).values(
                        client_message_id="msg-old",
                        conversation_id="conv-1",
                        created_at_ms=1_700_000_000_000,
                    ),
                )

            sqlalchemy_db.initialize_schema(engine, schema_version=2)

            with engine.connect() as connection:
                user_version = connection.execute(
                    sqlalchemy.text("PRAGMA user_version"),
                ).scalar_one()
                remaining = connection.execute(
                    sqlalchemy.select(
                        sqlalchemy_store.ClientMessageRow.client_message_id,
                    ),
                ).all()

            assert int(user_version) == 2
            assert remaining == []
        finally:
            engine.dispose()
