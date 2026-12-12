from __future__ import annotations

import datetime as dt
from typing import TYPE_CHECKING

from apollo_plugin.chat import sqlalchemy_store
from apollo_plugin.storage import sqlalchemy_db

if TYPE_CHECKING:
    import pathlib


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
