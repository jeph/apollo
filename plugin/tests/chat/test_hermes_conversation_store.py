from __future__ import annotations

import asyncio
import contextlib
import dataclasses
from typing import TYPE_CHECKING

import pytest
from tests.chat import hermes_store

from apollo_plugin.chat import (
    conversations,
    hermes_conversation_store,
    hermes_history_store,
)
from apollo_plugin.chat import domain as chat_domain

if TYPE_CHECKING:
    import pathlib
    from collections.abc import Generator, Sequence


_FAKE_TITLE_CONFLICT_CLS = type("TitleConflict", (Exception,), {})
_FAKE_SESSION_WRITE_GUARDED_CLS = type("SessionWriteGuarded", (Exception,), {})


@dataclasses.dataclass
class _FakeSessionRecord:
    session_id: str
    source: str = "apollo"
    chat_id: str | None = None
    thread_id: str | None = None
    session_key: str | None = None
    parent_session_id: str | None = None
    title: str | None = None
    title_source: str | None = None
    started_at: float = 1_700_000_000.0
    last_activity_at: float | None = None
    hidden: bool = False
    archived: bool = False


@dataclasses.dataclass
class _FakeRecencyEntry:
    session: _FakeSessionRecord
    last_active: float | None = None


@dataclasses.dataclass
class _FakeRevision:
    max_active_id: int


@dataclasses.dataclass
class _FakeWatermark:
    last_active: int | None


class _FakeSessionRepo:
    def __init__(self, entries: list[_FakeRecencyEntry]) -> None:
        self.entries = entries
        self.extra_by_key: dict[str, list[_FakeSessionRecord]] = {}
        self.set_title_calls: list[tuple[str, str]] = []
        self.delete_calls: list[tuple[str, bool, bool, str]] = []
        self.rename_error: Exception | None = None
        self.delete_error: Exception | None = None

    def list_gateway_sessions(
        self,
        *,
        platform: str | None = None,
        active_only: bool = True,
    ) -> Sequence[_FakeRecencyEntry]:
        del active_only
        if platform is None:
            return tuple(self.entries)
        return tuple(
            entry
            for entry in self.entries
            if entry.session.source.lower() == platform.lower()
        )

    def list_sessions(
        self,
        query: object,
        *,
        window: object = None,
        include_preview: bool = True,
    ) -> Sequence[_FakeRecencyEntry]:
        del window, include_preview
        session_key = getattr(query, "session_key", None)
        if not isinstance(session_key, str):
            return ()
        return tuple(
            _FakeRecencyEntry(row) for row in self.extra_by_key.get(session_key, ())
        )

    def get(self, session_id: str) -> _FakeSessionRecord | None:
        return next(
            (
                item.session
                for item in self.entries
                if item.session.session_id == session_id
            ),
            None,
        )

    def set_title(self, session_id: str, title: str | None) -> bool:
        if self.rename_error is not None:
            raise self.rename_error
        self.set_title_calls.append((session_id, title or ""))
        for entry in self.entries:
            if entry.session.session_id == session_id:
                entry.session.title = title
                entry.session.title_source = "user"
                return True
        return False

    def delete(
        self,
        session_id: str,
        *,
        refuse_guarded: bool = False,
        include_compression_chain: bool = False,
        media_root: str,
    ) -> tuple[str, ...]:
        if self.delete_error is not None:
            raise self.delete_error
        self.delete_calls.append(
            (session_id, refuse_guarded, include_compression_chain, media_root),
        )
        removed: list[str] = []
        remaining: list[_FakeRecencyEntry] = []
        for entry in self.entries:
            if entry.session.session_id == session_id:
                removed.append(session_id)
            else:
                remaining.append(entry)
        self.entries = remaining
        for key, rows in list(self.extra_by_key.items()):
            kept = [row for row in rows if row.session_id != session_id]
            if len(kept) != len(rows):
                if session_id not in removed:
                    removed.append(session_id)
                self.extra_by_key[key] = kept
        return tuple(removed)


class _FakeMessageRepo:
    def __init__(
        self,
        *,
        revisions: dict[str, int] | None = None,
        watermarks: dict[str, int | None] | None = None,
    ) -> None:
        self._revisions = revisions if revisions is not None else {}
        self._watermarks = watermarks if watermarks is not None else {}
        self.rows: tuple[hermes_store.Row, ...] = ()
        self.transcript_reads = 0

    def read_snapshot(self) -> contextlib.AbstractContextManager[object]:
        return contextlib.nullcontext()

    def read_transcript(
        self,
        session_id: object,
        *args: object,
    ) -> Sequence[hermes_store.Row]:
        del session_id, args
        self.transcript_reads += 1
        return self.rows

    def conversation_revision(
        self,
        session_id: str,
        *,
        include_lineage: bool = False,
    ) -> _FakeRevision:
        del include_lineage
        return _FakeRevision(max_active_id=self._revisions.get(session_id, 0))

    def active_watermark(self, session_id: str) -> _FakeWatermark:
        return _FakeWatermark(last_active=self._watermarks.get(session_id))


class _FakePersistenceStore:
    def __init__(
        self,
        sessions: _FakeSessionRepo,
        messages: _FakeMessageRepo,
    ) -> None:
        self.sessions = sessions
        self.messages = messages


def _make_opener(
    store: _FakePersistenceStore,
) -> hermes_conversation_store.hermes_persistence.PersistenceOpener:
    @contextlib.contextmanager
    def _open(
        path: pathlib.Path,
    ) -> Generator[_FakePersistenceStore, None, None]:
        del path
        yield store

    return _open


class TestHermesConversationStore:
    def test_should_list_only_visible_apollo_conversations_ordered_by_activity(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        sessions = _FakeSessionRepo(
            [
                _FakeRecencyEntry(
                    session=_FakeSessionRecord(
                        session_id="sess-old",
                        chat_id="conv-old",
                        title="Older chat",
                        title_source="llm",
                        started_at=1_700_000_000.0,
                    ),
                    last_active=1_700_000_100.0,
                ),
                _FakeRecencyEntry(
                    session=_FakeSessionRecord(
                        session_id="sess-new",
                        chat_id="conv-new",
                        title="Newest chat 🚀",
                        title_source="derived",
                        started_at=1_700_000_050.0,
                    ),
                    last_active=1_700_000_500.0,
                ),
                _FakeRecencyEntry(
                    session=_FakeSessionRecord(
                        session_id="sess-inbox",
                        chat_id="inbox",
                        title="Inbox",
                    ),
                    last_active=1_700_000_900.0,
                ),
                _FakeRecencyEntry(
                    session=_FakeSessionRecord(
                        session_id="sess-hidden",
                        chat_id="conv-hidden",
                        hidden=True,
                    ),
                    last_active=1_700_000_900.0,
                ),
                _FakeRecencyEntry(
                    session=_FakeSessionRecord(
                        session_id="sess-archived",
                        chat_id="conv-archived",
                        archived=True,
                    ),
                    last_active=1_700_000_900.0,
                ),
                _FakeRecencyEntry(
                    session=_FakeSessionRecord(
                        session_id="sess-discord",
                        source="discord",
                        chat_id="conv-discord",
                    ),
                    last_active=1_700_000_900.0,
                ),
            ],
        )
        messages = _FakeMessageRepo(
            revisions={"sess-old": 14, "sess-new": 0},
            watermarks={"sess-new": 27},
        )
        adapter = hermes_conversation_store.HermesConversationStore(
            hermes_history_store.HermesHistoryStore(
                tmp_path,
                persistence=hermes_store.persistence(
                    _make_opener(_FakePersistenceStore(sessions, messages))
                ),
            ),
        )

        result = asyncio.run(adapter.list_conversations())

        assert result == (
            conversations.ConversationSummary(
                conversation_id="conv-new",
                title="Newest chat 🚀",
                title_source=conversations.TitleSource.DERIVED,
                latest_message_id=27,
                created_at_ms=1_700_000_050_000,
                updated_at_ms=1_700_000_500_000,
            ),
            conversations.ConversationSummary(
                conversation_id="conv-old",
                title="Older chat",
                title_source=conversations.TitleSource.LLM,
                latest_message_id=14,
                created_at_ms=1_700_000_000_000,
                updated_at_ms=1_700_000_100_000,
            ),
        )

    def test_should_read_title_metadata_without_history_or_a_raw_message_id(
        self, tmp_path: pathlib.Path
    ) -> None:
        session = _FakeSessionRecord(
            session_id="sess-1", chat_id="conv-1", title="Dinner", title_source="llm"
        )
        sessions = _FakeSessionRepo(
            [_FakeRecencyEntry(session, last_active=1_700_000_500.0)]
        )
        messages = _FakeMessageRepo(revisions={"sess-1": 12}, watermarks={"sess-1": 12})
        messages.rows = (
            hermes_store.Row(id=11, role="assistant", content="Dinner is booked"),
            hermes_store.Row(id=12, role="tool", content="Internal result"),
        )
        adapter = hermes_conversation_store.HermesConversationStore(
            hermes_history_store.HermesHistoryStore(
                tmp_path,
                persistence=hermes_store.persistence(
                    _make_opener(_FakePersistenceStore(sessions, messages))
                ),
            ),
        )
        expected = conversations.ConversationSummary(
            conversation_id="conv-1",
            title="Dinner",
            title_source=conversations.TitleSource.LLM,
            latest_message_id=None,
            created_at_ms=1_700_000_000_000,
            updated_at_ms=1_700_000_500_000,
        )

        metadata = asyncio.run(
            adapter.get_conversation("conv-1", include_history=False)
        )

        assert metadata == expected
        assert messages.transcript_reads == 0
        assert asyncio.run(adapter.get_conversation("conv-1")) == dataclasses.replace(
            expected, latest_message_id=11
        )
        assert asyncio.run(adapter.list_conversations()) == (
            dataclasses.replace(
                expected,
                latest_message_id=11,
                latest_message_preview="Dinner is booked",
            ),
        )

    def test_should_rename_session_and_map_title_conflict_and_not_found(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        sessions = _FakeSessionRepo(
            [
                _FakeRecencyEntry(
                    session=_FakeSessionRecord(
                        session_id="sess-1",
                        chat_id="conv-1",
                        title="Original",
                        title_source="derived",
                        started_at=1_700_000_000.0,
                    ),
                    last_active=1_700_000_200.0,
                ),
            ],
        )
        messages = _FakeMessageRepo(revisions={"sess-1": 9})
        opener = _make_opener(_FakePersistenceStore(sessions, messages))
        adapter = hermes_conversation_store.HermesConversationStore(
            hermes_history_store.HermesHistoryStore(
                tmp_path, persistence=hermes_store.persistence(opener)
            ),
        )

        renamed = asyncio.run(
            adapter.rename_conversation("conv-1", "Renamed Thread"),
        )
        assert renamed == conversations.ConversationSummary(
            conversation_id="conv-1",
            title="Renamed Thread",
            title_source=conversations.TitleSource.USER,
            latest_message_id=9,
            created_at_ms=1_700_000_000_000,
            updated_at_ms=1_700_000_200_000,
        )
        assert sessions.set_title_calls == [("sess-1", "Renamed Thread")]

        with pytest.raises(conversations.ConversationNotFoundError):
            asyncio.run(adapter.rename_conversation("conv-missing", "Nope"))

        sessions.rename_error = _FAKE_TITLE_CONFLICT_CLS("already used")
        with pytest.raises(conversations.ConversationConflictError):
            asyncio.run(adapter.rename_conversation("conv-1", "Duplicate"))

        sessions.rename_error = ValueError("too long")
        with pytest.raises(chat_domain.InvalidChatParamsError):
            asyncio.run(adapter.rename_conversation("conv-1", "Too Long"))

    def test_should_delete_session_clean_routes_and_map_write_guard_conflict(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        sessions = _FakeSessionRepo(
            [
                _FakeRecencyEntry(
                    session=_FakeSessionRecord(
                        session_id="sess-tip",
                        chat_id="conv-del",
                        session_key="agent:main:apollo:dm:conv-del",
                    ),
                ),
            ],
        )
        messages = _FakeMessageRepo()
        cleaned_routes: list[tuple[str, ...]] = []
        opener = _make_opener(_FakePersistenceStore(sessions, messages))
        adapter = hermes_conversation_store.HermesConversationStore(
            hermes_history_store.HermesHistoryStore(
                tmp_path,
                persistence=hermes_store.persistence(opener, media=tmp_path / "media"),
            ),
            route_cleaner=lambda ids: cleaned_routes.append(tuple(ids)),
        )

        sessions.delete_error = _FAKE_SESSION_WRITE_GUARDED_CLS("active turn")
        with pytest.raises(conversations.ConversationConflictError):
            asyncio.run(adapter.delete_conversation("conv-del"))
        assert cleaned_routes == []

        sessions.delete_error = None
        deleted = asyncio.run(adapter.delete_conversation("conv-del"))
        assert deleted is True
        assert sessions.delete_calls == [
            ("sess-tip", True, True, str(tmp_path / "media")),
        ]
        assert cleaned_routes == [("sess-tip",)]

        deleted_again = asyncio.run(adapter.delete_conversation("conv-del"))
        assert deleted_again is False
