from __future__ import annotations

from typing import TYPE_CHECKING

import sqlalchemy

from apollo_plugin.chat import domain as chat_domain
from apollo_plugin.chat import message_store, sqlalchemy_store
from apollo_plugin.inbox import sqlalchemy_store as inbox_storage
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
            sqlalchemy_db.initialize_schema(engine, now_ms=lambda: 0)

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
            sqlalchemy_db.initialize_schema(engine, now_ms=lambda: 0, schema_version=1)
            with engine.begin() as connection:
                connection.execute(
                    sqlalchemy.insert(sqlalchemy_store.ClientMessageRow).values(
                        client_message_id="msg-old",
                        created_at_ms=1_700_000_000_000,
                    ),
                )

            sqlalchemy_db.initialize_schema(engine, now_ms=lambda: 0, schema_version=2)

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

    def test_should_keep_new_ids_above_those_devices_saw_before_tables_were_recreated(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        engine = sqlalchemy_db.create_sqlite_engine(tmp_path / "apollo.db")
        inbox = inbox_storage.SqlAlchemyInboxStore(engine)
        messages = message_store.SqlAlchemyMessageStore(engine)
        reply = chat_domain.ChatMessageEvent(
            conversation_id="chat-1",
            role=chat_domain.MessageRole.ASSISTANT,
            content="Done",
            timestamp_ms=1_700_000_000_000,
        )
        try:
            sqlalchemy_db.initialize_schema(
                engine, schema_version=1, now_ms=lambda: 1_700_000_000_000
            )
            for content in ("First", "Second"):
                inbox.add(title=None, content=content, created_at_ms=1)
            read_card_id = inbox.latest_id()
            synced_revision = inbox.changes(after_revision=0, limit=2)[-1][0]
            read_message_id = messages.save(reply).message_id

            sqlalchemy_db.initialize_schema(
                engine, schema_version=2, now_ms=lambda: 1_700_000_001_000
            )
            card = inbox.add(title=None, content="Third", created_at_ms=1)
            message_id = messages.save(reply).message_id

            assert card.card_id > read_card_id
            assert read_message_id is not None
            assert message_id is not None
            assert message_id > read_message_id
            changes = inbox.changes(after_revision=synced_revision, limit=1)
            assert [changed for _, changed in changes] == [card]
        finally:
            engine.dispose()
