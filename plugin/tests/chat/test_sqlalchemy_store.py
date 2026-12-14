from __future__ import annotations

import concurrent.futures
import datetime as dt
import threading
from typing import TYPE_CHECKING

from apollo_plugin.chat import conversations, sqlalchemy_store
from apollo_plugin.storage import sqlalchemy_db

if TYPE_CHECKING:
    import pathlib


class TestSqlAlchemyConversationReadStore:
    def test_should_keep_the_furthest_read_per_conversation_across_restarts(
        self, tmp_path: pathlib.Path
    ) -> None:
        path = tmp_path / "apollo.db"
        engine = sqlalchemy_db.create_sqlite_engine(path)
        try:
            sqlalchemy_db.initialize_schema(engine)
            store = sqlalchemy_store.SqlAlchemyConversationReadStore(engine)
            store.advance("one", 12)
            store.advance("two", 8)
            store.advance("one", 2**34)
        finally:
            engine.dispose()

        engine = sqlalchemy_db.create_sqlite_engine(path)
        try:
            sqlalchemy_db.initialize_schema(engine)
            store = sqlalchemy_store.SqlAlchemyConversationReadStore(engine)
            assert store.advance("one", 10) == conversations.ConversationRead(
                "one", 2**34, advanced=False
            )
            assert store.list_reads() == {"one": 2**34, "two": 8}
        finally:
            engine.dispose()

    def test_should_accept_the_highest_competing_read_exactly_once(
        self, tmp_path: pathlib.Path
    ) -> None:
        engine = sqlalchemy_db.create_sqlite_engine(tmp_path / "apollo.db")
        barrier = threading.Barrier(4, timeout=3)
        try:
            sqlalchemy_db.initialize_schema(engine)
            store = sqlalchemy_store.SqlAlchemyConversationReadStore(engine)

            def submit(through_id: int) -> conversations.ConversationRead:
                barrier.wait()
                return store.advance("thread", through_id)

            with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
                results = list(pool.map(submit, [5, 10, 7, 10]))

            assert (
                results.count(
                    conversations.ConversationRead("thread", 10, advanced=True)
                )
                == 1
            )
            assert (
                results.count(
                    conversations.ConversationRead("thread", 10, advanced=False)
                )
                >= 1
            )
            assert store.list_reads() == {"thread": 10}
        finally:
            engine.dispose()


class TestConversationEmojiStore:
    def test_should_keep_successful_and_failed_attempts_across_restarts(
        self, tmp_path: pathlib.Path
    ) -> None:
        path = tmp_path / "apollo.db"
        engine = sqlalchemy_db.create_sqlite_engine(path)
        try:
            sqlalchemy_db.initialize_schema(engine)
            store = sqlalchemy_store.SqlAlchemyConversationEmojiStore(engine)
            assert store.claim("weather")
            assert store.claim("unavailable")
            assert store.save("weather", "🌤️")
        finally:
            engine.dispose()

        engine = sqlalchemy_db.create_sqlite_engine(path)
        try:
            store = sqlalchemy_store.SqlAlchemyConversationEmojiStore(engine)
            assert not store.claim("weather")
            assert not store.claim("unavailable")
            assert not store.save("weather", "🌧️")
            assert store.list_emojis() == {"weather": "🌤️"}
            store.delete("unavailable")
            assert not store.save("unavailable", "🐛")
            store.delete("weather")
            assert store.list_emojis() == {}
        finally:
            engine.dispose()


class TestSqlAlchemyClientMessageDedupStore:
    def test_should_persist_dedup_ids_across_restarts_and_reject_duplicates(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        db_path = tmp_path / "apollo.db"
        now = dt.datetime(2026, 12, 11, 16, 0, tzinfo=dt.UTC)

        store_one = sqlalchemy_store.SqlAlchemyClientMessageDedupStore(
            sqlalchemy_db.create_sqlite_engine(db_path),
        )
        try:
            assert store_one.try_record("msg-1", "conv-a", now) is True
            assert store_one.try_record("msg-1", "conv-a", now) is False
        finally:
            store_one.close()

        store_two = sqlalchemy_store.SqlAlchemyClientMessageDedupStore(
            sqlalchemy_db.create_sqlite_engine(db_path),
        )
        try:
            assert store_two.try_record("msg-1", "conv-a", now) is False
            assert store_two.try_record("msg-2", "conv-a", now) is True
        finally:
            store_two.close()

    def test_should_allow_re_recording_after_delete_and_prune_old_entries(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        db_path = tmp_path / "apollo.db"
        base = dt.datetime(2026, 12, 11, 16, 0, tzinfo=dt.UTC)
        store = sqlalchemy_store.SqlAlchemyClientMessageDedupStore(
            sqlalchemy_db.create_sqlite_engine(db_path),
        )
        try:
            assert store.try_record("msg-old", "conv-a", base - dt.timedelta(days=10))
            assert store.try_record("msg-new", "conv-a", base)
            assert store.try_record("msg-rollback", "conv-a", base)

            store.delete("msg-rollback")
            assert store.try_record("msg-rollback", "conv-a", base) is True

            pruned = store.prune_older_than(base - dt.timedelta(days=7))
            assert pruned == 1
            assert store.try_record("msg-old", "conv-a", base) is True
            assert store.try_record("msg-new", "conv-a", base) is False
        finally:
            store.close()
