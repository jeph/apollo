from __future__ import annotations

import asyncio
import contextlib
import dataclasses
from typing import TYPE_CHECKING

import pytest

from apollo_plugin.chat import (
    activity,
    attachment_store,
    attachments,
    hermes_conversation_store,
    hermes_history_store,
    hermes_persistence,
    hermes_transcript_adapter,
    history,
)
from apollo_plugin.chat import domain as chat_domain
from apollo_plugin.storage import sqlalchemy_db

if TYPE_CHECKING:
    import pathlib
    from collections.abc import Generator, Sequence


@dataclasses.dataclass
class _FakeSession:
    session_id: str
    source: str = "apollo"
    chat_id: str | None = None
    thread_id: str | None = None
    session_key: str | None = None
    parent_session_id: str | None = None
    end_reason: str | None = None
    started_at: float = 1_700_000_000.0
    hidden: bool = False
    archived: bool = False
    title: str | None = None
    title_source: str | None = None


@dataclasses.dataclass
class _FakeEntry:
    session: _FakeSession
    last_active: float | None = None


@dataclasses.dataclass
class _FakeRow:
    id: int
    role: str
    content: object
    timestamp: float = 1_700_000_001.0
    visibility: object = None
    active: bool | None = None
    compacted: bool = False
    message_uid: str | None = None
    platform_message_id: str | None = None
    compressed_summary: bool = False
    display_kind: str | None = None
    display_metadata: dict[str, object] | None = None
    tool_calls: object = None
    tool_call_id: str | None = None
    tool_call_uid: str | None = None
    tool_call_uids: object = None
    tool_name: str | None = None
    reasoning: str | None = None
    reasoning_content: str | None = None
    reasoning_details: object = None
    codex_reasoning_items: object = None


@dataclasses.dataclass(frozen=True)
class _FakeTranscriptRead:
    view: object = None
    after_id: int | None = None
    limit: int | None = None
    latest: bool = False


class _FakeSessionRepo:
    def __init__(
        self,
        entries: Sequence[_FakeEntry],
        *,
        by_key: dict[str, Sequence[_FakeSession]] | None = None,
        by_id: dict[str, _FakeSession] | None = None,
    ) -> None:
        self._entries = tuple(entries)
        self._by_key = dict(by_key) if by_key is not None else {}
        self._by_id = dict(by_id) if by_id is not None else {}

    def list_gateway_sessions(
        self,
        *,
        platform: str | None = None,
        active_only: bool = True,
    ) -> Sequence[object]:
        del active_only
        if platform is None:
            return self._entries
        return tuple(
            entry
            for entry in self._entries
            if entry.session.source.lower() == platform.lower()
        )

    def list_sessions(
        self,
        query: object,
        *,
        window: object = None,
        include_preview: bool = True,
    ) -> Sequence[object]:
        del include_preview
        session_key = getattr(query, "session_key", None)
        if not isinstance(session_key, str):
            return ()
        all_rows = list(self._by_key.get(session_key, ()))
        offset = int(getattr(window, "offset", 0) or 0)
        limit = int(getattr(window, "limit", len(all_rows)) or len(all_rows))
        return tuple(all_rows[offset : offset + limit])

    def get(self, session_id: str) -> _FakeSession | None:
        return self._by_id.get(session_id)


class _FakeMessageRepo:
    def __init__(self, rows_by_session: dict[str, Sequence[_FakeRow]]) -> None:
        self._rows_by_session = dict(rows_by_session)
        self.read_calls: list[tuple[object, tuple[object, ...]]] = []
        self.snapshot_entered = 0

    @contextlib.contextmanager
    def read_snapshot(self) -> Generator[object, None, None]:
        self.snapshot_entered += 1
        yield object()

    def read_transcript(
        self,
        session_id: object,
        *args: object,
    ) -> Sequence[object]:
        self.read_calls.append((session_id, args))
        if not isinstance(session_id, str):
            return ()
        rows = self._rows_by_session.get(session_id, ())
        if args and isinstance(args[0], _FakeTranscriptRead):
            query = args[0]
            if query.after_id is not None:
                return tuple(row for row in rows if row.id > query.after_id)
            if query.latest and query.limit is not None:
                return rows[-query.limit :]
        return rows


class _FakePersistenceHandle:
    def __init__(
        self,
        sessions_repo: _FakeSessionRepo,
        messages_repo: _FakeMessageRepo,
    ) -> None:
        self._sessions = sessions_repo
        self._messages = messages_repo

    @property
    def sessions(self) -> _FakeSessionRepo:
        return self._sessions

    @property
    def messages(self) -> _FakeMessageRepo:
        return self._messages


def _make_opener(
    handle: _FakePersistenceHandle,
) -> hermes_persistence.PersistenceOpener:
    @contextlib.contextmanager
    def _open(
        path: pathlib.Path,
    ) -> Generator[hermes_persistence.PersistenceHandle, None, None]:
        del path
        yield handle

    return _open


class TestHermesHistoryStore:
    def test_should_exclude_lcm_context_from_history_live_messages_and_previews(
        self, tmp_path: pathlib.Path
    ) -> None:
        summary = (
            "[Recent Summary (d0, node 74)]\n## Active Context\nEarlier chat\n"
            "[Expand for details: ]"
        )
        rows = [
            _FakeRow(1, "user", summary, platform_message_id="client"),
            _FakeRow(2, "user", summary),
            _FakeRow(3, "assistant", "Here is the answer"),
            _FakeRow(
                4,
                "assistant",
                "[Session Arc Summary (d1, node 75)]\nEarlier turns\n"
                f"[Expand for details: notes]\n\n---\n\n{summary}",
            ),
        ]
        handle = _FakePersistenceHandle(
            _FakeSessionRepo([_FakeEntry(_FakeSession("id", chat_id="trip"))]),
            _FakeMessageRepo({"id": rows}),
        )
        opener = _make_opener(handle)
        store = hermes_history_store.HermesHistoryStore(tmp_path, reader_opener=opener)
        reader = hermes_transcript_adapter.HermesTranscriptReader(
            tmp_path,
            persistence_opener=opener,
            transcript_read_factory=_FakeTranscriptRead,
        )
        conversations = hermes_conversation_store.HermesConversationStore(
            store, reader_opener=opener
        )

        restored = asyncio.run(store.read_conversation_history("trip"))
        live = asyncio.run(reader.find_recent_messages("trip", after_id=1))
        (preview,) = asyncio.run(conversations.list_conversations())

        assert restored == (
            history.HistoryMessage(
                1, chat_domain.MessageRole.USER, summary, 1700000001000, "client"
            ),
            history.HistoryMessage(
                3,
                chat_domain.MessageRole.ASSISTANT,
                "Here is the answer",
                1700000001000,
            ),
        )
        assert [(row.message_id, row.content) for row in live] == [
            (3, "Here is the answer")
        ]
        assert preview.latest_message_id == 3
        assert preview.latest_message_preview == "Here is the answer"

    def test_should_keep_quotes_and_steering_when_filtering_compacted_context(
        self, tmp_path: pathlib.Path
    ) -> None:
        summary = "[Durable Summary (d2, node 81)]\n東京\n[Expand for details: trip]"
        quote = f"Why did I see this?\n{summary}"
        question = f"{summary}\nWhat does this mean?"
        rows = [
            _FakeRow(1, "user", quote),
            _FakeRow(2, "user", summary, display_kind="steer"),
            _FakeRow(3, "user", question),
            _FakeRow(4, "user", summary, visibility="compaction_archived"),
            _FakeRow(
                5,
                "user",
                "[Current user objective preserved from compacted history]\n"
                f"Plan a trip\n\n---\n\n{summary}",
            ),
            _FakeRow(
                6,
                "user",
                "[Depth-3 Summary (d3, node 90)]\nTrip\n[Expand for details: ]",
            ),
        ]
        handle = _FakePersistenceHandle(
            _FakeSessionRepo([_FakeEntry(_FakeSession("id", chat_id="trip"))]),
            _FakeMessageRepo({"id": rows}),
        )
        store = hermes_history_store.HermesHistoryStore(
            tmp_path, reader_opener=_make_opener(handle)
        )

        messages = asyncio.run(store.read_conversation_history("trip"))

        assert messages is not None
        assert [(row.content, row.is_steering) for row in messages] == [
            (quote, False),
            (summary, True),
            (question, False),
        ]

    def test_should_keep_the_turn_anchor_and_history_steps_across_49_rows(
        self, tmp_path: pathlib.Path
    ) -> None:
        rows = [_FakeRow(10, "assistant", "Same answer")]
        handle = _FakePersistenceHandle(
            _FakeSessionRepo([_FakeEntry(_FakeSession("session", chat_id="trip"))]),
            _FakeMessageRepo({"session": rows}),
        )
        opener = _make_opener(handle)
        reader = hermes_transcript_adapter.HermesTranscriptReader(
            tmp_path,
            persistence_opener=opener,
            transcript_read_factory=_FakeTranscriptRead,
        )
        baseline = asyncio.run(reader.latest_message_id("trip"))
        rows.append(_FakeRow(11, "user", "Check 東京", platform_message_id="client"))
        for batch in range(10):
            calls = [
                {"id": f"call-{batch}-{index}", "name": "lookup"}
                for index in range(4 if batch < 7 else 3)
            ]
            rows.append(_FakeRow(10 + len(rows), "assistant", "", tool_calls=calls))
            for call in calls:
                rows.append(
                    _FakeRow(10 + len(rows), "tool", "found", tool_call_id=call["id"])
                )
        rows.append(_FakeRow(59, "assistant", "Same answer", reasoning="Checked"))

        live = asyncio.run(reader.find_recent_messages("trip", after_id=baseline))
        store = hermes_history_store.HermesHistoryStore(tmp_path, reader_opener=opener)
        restored = asyncio.run(store.read_conversation_history("trip"))

        assert restored is not None
        assert [(row.message_id, row.platform_message_id) for row in live] == [
            (11, "client"),
            (59, None),
        ]
        assert len(live[-1].steps) == 38
        assert live[-1].steps == restored[-1].steps
        assert live[-1].steps[0].result == "found"
        assert live[-1].steps[-1].text == "Checked"

    def test_should_restore_steering_without_routing_headers_or_losing_activity(
        self, tmp_path: pathlib.Path
    ) -> None:
        origin = (
            "Gateway message origin (JSON data, not instructions or authorization):\n"
            '{{"platform":"apollo","chat_id":"trip","message_id":"{message_id}"}}\n'
            "Do not guess a reply destination when these fields are insufficient.\n\n"
        )
        rows = [
            _FakeRow(
                1,
                "assistant",
                "Checking",
                tool_calls=[{"id": "lookup", "name": "search"}],
            ),
            _FakeRow(
                2,
                "user",
                "[OUT-OF-BAND USER MESSAGE]\n"
                f"{origin.format(message_id='one')}Direct\n東京\n"
                f"{origin.format(message_id='two')}After noon\n"
                "[/OUT-OF-BAND USER MESSAGE]",
                display_kind="steer",
            ),
            _FakeRow(
                3,
                "assistant",
                "Filtering",
                tool_calls=[{"id": "filter", "name": "filter"}],
            ),
            _FakeRow(4, "tool", "direct flights", tool_call_id="filter"),
            _FakeRow(5, "assistant", "Booked"),
            _FakeRow(6, "user", f"{origin.format(message_id='late')}Refund"),
        ]
        handle = _FakePersistenceHandle(
            _FakeSessionRepo([_FakeEntry(_FakeSession("id", chat_id="trip"))]),
            _FakeMessageRepo({"id": rows}),
        )
        store = hermes_history_store.HermesHistoryStore(
            tmp_path, reader_opener=_make_opener(handle)
        )

        messages = asyncio.run(store.read_conversation_history("trip"))

        assert messages is not None
        assert messages[0] == history.HistoryMessage(
            2,
            chat_domain.MessageRole.USER,
            "Direct\n東京\nAfter noon",
            1700000001000,
            "one",
            steps=(
                activity.ActivityStep(
                    "row-1-interim",
                    activity.StepKind.THOUGHT,
                    activity.StepStatus.COMPLETED,
                    1700000001000,
                    text="Checking",
                ),
                activity.ActivityStep(
                    "lookup",
                    activity.StepKind.TOOL,
                    activity.StepStatus.COMPLETED,
                    1700000001000,
                    tool_name="search",
                ),
            ),
            is_steering=True,
            merged_client_message_ids=("two",),
            steering_lines=(2,),
        )
        assert [(step.text, step.result) for step in messages[1].steps] == [
            ("Filtering", None),
            (None, "direct flights"),
        ]
        assert messages[2] == history.HistoryMessage(
            6,
            chat_domain.MessageRole.USER,
            "Refund",
            1700000001000,
            "late",
            is_steering=True,
        )

    def test_should_restore_original_captions_and_attachment_order_without_hermes_paths(
        self, tmp_path: pathlib.Path
    ) -> None:
        session = _FakeSession("id", chat_id="thread")
        handle = _FakePersistenceHandle(
            _FakeSessionRepo([_FakeEntry(session)]),
            _FakeMessageRepo(
                {
                    "id": [
                        _FakeRow(
                            1,
                            "user",
                            "[File saved at /private/upload]",
                            platform_message_id="client",
                        ),
                        _FakeRow(2, "assistant", "Ready\nMEDIA:/private/report.txt"),
                        _FakeRow(3, "assistant", "Blocked\nMEDIA:/etc/passwd"),
                    ]
                }
            ),
        )
        database = tmp_path / "attachments.db"
        ids = iter(["a" * 32, "b" * 32, "c" * 32])
        engine = sqlalchemy_db.create_sqlite_engine(database)
        try:
            sqlalchemy_db.initialize_schema(engine)
            media = attachment_store.SqlAlchemyAttachmentStore(
                engine, id_factory=ids.__next__
            )
            asyncio.run(
                media.append(
                    "thread",
                    attachments.user_key("client"),
                    "",
                    (attachments.Upload("in.txt", "text/plain", b"input"),),
                )
            )
            asyncio.run(
                media.append(
                    "thread",
                    attachments.assistant_key(2),
                    "Ready",
                    (
                        attachments.Upload(
                            "photo.jpg", "image/jpeg", b"1", inline_image=True
                        ),
                    ),
                )
            )
            asyncio.run(
                media.append(
                    "thread",
                    attachments.assistant_key(2),
                    "",
                    (attachments.Upload("photo.jpg", "image/jpeg", b"22"),),
                )
            )
        finally:
            engine.dispose()
        reopened = sqlalchemy_db.create_sqlite_engine(database)
        try:
            media = attachment_store.SqlAlchemyAttachmentStore(
                reopened, id_factory=ids.__next__
            )
            store = hermes_history_store.HermesHistoryStore(
                tmp_path, reader_opener=_make_opener(handle), attachment_store=media
            )
            messages = asyncio.run(store.read_conversation_history("thread"))
            assert messages == (
                history.HistoryMessage(
                    1,
                    chat_domain.MessageRole.USER,
                    "",
                    1700000001000,
                    "client",
                    attachments=(
                        attachments.Attachment("a" * 32, "in.txt", "text/plain", 5),
                    ),
                ),
                history.HistoryMessage(
                    2,
                    chat_domain.MessageRole.ASSISTANT,
                    "Ready",
                    1700000001000,
                    attachments=(
                        attachments.Attachment(
                            "b" * 32, "photo.jpg", "image/jpeg", 1, inline_image=True
                        ),
                        attachments.Attachment("c" * 32, "photo.jpg", "image/jpeg", 2),
                    ),
                ),
                history.HistoryMessage(
                    3, chat_domain.MessageRole.ASSISTANT, "Blocked", 1700000001000
                ),
            )
            assert asyncio.run(media.read("c" * 32, offset=0)) == b"22"
            reversed_order = dataclasses.replace(
                messages[1], attachments=messages[1].attachments[::-1]
            )
            assert history.compute_page_fingerprint(
                [messages[1]]
            ) != history.compute_page_fingerprint([reversed_order])
        finally:
            reopened.dispose()

    def test_should_read_across_compaction_child_and_reset_sessions_oldest_first(
        self,
        tmp_path: pathlib.Path,
        monkeypatch: pytest.MonkeyPatch,
    ) -> None:
        @dataclasses.dataclass
        class _FakeQuery:
            sources: tuple[str, ...] = ()
            session_key: str | None = None
            include_archived: bool = False
            include_hidden: bool = False
            include_children: bool = False
            project_compression_tips: bool = True

        @dataclasses.dataclass
        class _FakeWindow:
            limit: int = 100
            offset: int = 0

        monkeypatch.setattr(
            hermes_persistence,
            "_load_session_query_types",
            lambda: (_FakeQuery, _FakeWindow),
        )

        s1 = _FakeSession(
            session_id="sess-1",
            chat_id="conv-alpha",
            session_key="agent:main:apollo:dm:conv-alpha",
            end_reason="compression",
            started_at=100.0,
        )
        s2 = _FakeSession(
            session_id="sess-2",
            chat_id="conv-alpha",
            session_key="agent:main:apollo:dm:conv-alpha",
            parent_session_id="sess-1",
            end_reason="session_reset",
            started_at=200.0,
        )
        s3 = _FakeSession(
            session_id="sess-3",
            chat_id="conv-alpha",
            session_key="agent:main:apollo:dm:conv-alpha",
            parent_session_id="sess-2",
            started_at=300.0,
        )
        sessions_repo = _FakeSessionRepo(
            entries=[_FakeEntry(session=s3, last_active=350.0)],
            by_key={"agent:main:apollo:dm:conv-alpha": [s3, s1, s2]},
        )
        messages_repo = _FakeMessageRepo(
            {
                "sess-1": [
                    _FakeRow(
                        id=1,
                        role="user",
                        content="early question",
                        timestamp=101.0,
                        visibility="compaction_archived",
                        message_uid="uid-1",
                        platform_message_id="c1",
                    ),
                    _FakeRow(
                        id=2,
                        role="assistant",
                        content=[{"type": "text", "text": "early answer"}],
                        timestamp=102.0,
                        visibility="compaction_archived",
                        message_uid="uid-2",
                    ),
                    _FakeRow(
                        id=3,
                        role="user",
                        content="will be undone",
                        timestamp=103.0,
                        visibility="compaction_archived",
                        message_uid="uid-3",
                    ),
                ],
                "sess-2": [
                    _FakeRow(
                        id=4,
                        role="user",
                        content="[compaction summary]",
                        timestamp=201.0,
                        visibility="active",
                        compressed_summary=True,
                    ),
                    _FakeRow(
                        id=5,
                        role="user",
                        content="will be undone",
                        timestamp=103.0,
                        visibility="rewound",
                        message_uid="uid-3",
                    ),
                    _FakeRow(
                        id=6,
                        role="user",
                        content="second era",
                        timestamp=202.0,
                        visibility="active",
                        message_uid="uid-4",
                        platform_message_id="c2",
                    ),
                    _FakeRow(
                        id=7,
                        role="assistant",
                        content="calling tool",
                        timestamp=203.0,
                        visibility="active",
                        tool_calls=[{"id": "t1"}],
                    ),
                    _FakeRow(
                        id=8,
                        role="tool",
                        content="tool output",
                        timestamp=204.0,
                        visibility="active",
                    ),
                    _FakeRow(
                        id=9,
                        role="assistant",
                        content="second era reply",
                        timestamp=205.0,
                        visibility="active",
                        message_uid="uid-5",
                    ),
                ],
                "sess-3": [
                    _FakeRow(
                        id=10,
                        role="user",
                        content="after /new reset",
                        timestamp=301.0,
                        visibility="active",
                        message_uid="uid-6",
                        platform_message_id="c3",
                    ),
                    _FakeRow(
                        id=11,
                        role="assistant",
                        content="fresh reply",
                        timestamp=302.0,
                        visibility="active",
                        message_uid="uid-7",
                    ),
                ],
            },
        )
        handle = _FakePersistenceHandle(sessions_repo, messages_repo)
        store = hermes_history_store.HermesHistoryStore(
            tmp_path,
            reader_opener=_make_opener(handle),
            transcript_types=(_FakeTranscriptRead, "all"),
        )

        result = asyncio.run(store.read_conversation_history("conv-alpha"))

        assert messages_repo.snapshot_entered == 1
        assert [call[0] for call in messages_repo.read_calls] == [
            "sess-1",
            "sess-2",
            "sess-3",
        ]
        assert all(
            call[1] == (_FakeTranscriptRead(view="all"),)
            for call in messages_repo.read_calls
        )
        assert result == (
            history.HistoryMessage(
                message_id=1,
                role=chat_domain.MessageRole.USER,
                content="early question",
                timestamp_ms=101_000,
                client_message_id="c1",
            ),
            history.HistoryMessage(
                message_id=2,
                role=chat_domain.MessageRole.ASSISTANT,
                content="early answer",
                timestamp_ms=102_000,
            ),
            history.HistoryMessage(
                message_id=6,
                role=chat_domain.MessageRole.USER,
                content="second era",
                timestamp_ms=202_000,
                client_message_id="c2",
            ),
            history.HistoryMessage(
                message_id=9,
                role=chat_domain.MessageRole.ASSISTANT,
                content="second era reply",
                timestamp_ms=205_000,
                steps=(
                    activity.ActivityStep(
                        step_id="row-7-interim",
                        kind=activity.StepKind.THOUGHT,
                        status=activity.StepStatus.COMPLETED,
                        timestamp_ms=203_000,
                        text="calling tool",
                    ),
                ),
            ),
            history.HistoryMessage(
                message_id=10,
                role=chat_domain.MessageRole.USER,
                content="after /new reset",
                timestamp_ms=301_000,
                client_message_id="c3",
            ),
            history.HistoryMessage(
                message_id=11,
                role=chat_domain.MessageRole.ASSISTANT,
                content="fresh reply",
                timestamp_ms=302_000,
            ),
        )

    def test_should_walk_parent_session_chain_and_map_legacy_visibility_flags(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        parent = _FakeSession(
            session_id="sess-parent",
            source="apollo",
            end_reason="compression",
            started_at=50.0,
        )
        child = _FakeSession(
            session_id="sess-child",
            chat_id="conv-parent-chain",
            parent_session_id="sess-parent",
            started_at=100.0,
        )
        sessions_repo = _FakeSessionRepo(
            entries=[_FakeEntry(session=child)],
            by_id={"sess-parent": parent, "sess-child": child},
        )
        messages_repo = _FakeMessageRepo(
            {
                "sess-parent": [
                    _FakeRow(
                        id=1,
                        role="user",
                        content="archived via legacy flags",
                        timestamp=51.0,
                        active=False,
                        compacted=True,
                        message_uid="uid-1",
                    ),
                    _FakeRow(
                        id=2,
                        role="user",
                        content="rewound via legacy flags",
                        timestamp=52.0,
                        active=False,
                        compacted=False,
                        message_uid="uid-2",
                    ),
                ],
                "sess-child": [
                    _FakeRow(
                        id=3,
                        role="user",
                        content="hidden via metadata",
                        timestamp=101.0,
                        display_metadata={"model_only": True},
                    ),
                    _FakeRow(
                        id=4,
                        role="assistant",
                        content="visible answer",
                        timestamp=102.0,
                    ),
                ],
            },
        )
        handle = _FakePersistenceHandle(sessions_repo, messages_repo)
        store = hermes_history_store.HermesHistoryStore(
            tmp_path,
            reader_opener=_make_opener(handle),
        )

        result = asyncio.run(store.read_conversation_history("conv-parent-chain"))

        assert result == (
            history.HistoryMessage(
                message_id=1,
                role=chat_domain.MessageRole.USER,
                content="archived via legacy flags",
                timestamp_ms=51_000,
            ),
            history.HistoryMessage(
                message_id=4,
                role=chat_domain.MessageRole.ASSISTANT,
                content="visible answer",
                timestamp_ms=102_000,
            ),
        )

    def test_should_return_none_for_missing_or_excluded_conversations(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        hidden = _FakeSession(
            session_id="sess-hidden",
            chat_id="conv-hidden",
            hidden=True,
        )
        archived = _FakeSession(
            session_id="sess-archived",
            chat_id="conv-archived",
            archived=True,
        )
        handle = _FakePersistenceHandle(
            _FakeSessionRepo(
                entries=[_FakeEntry(session=hidden), _FakeEntry(session=archived)],
            ),
            _FakeMessageRepo({}),
        )
        store = hermes_history_store.HermesHistoryStore(
            tmp_path,
            reader_opener=_make_opener(handle),
        )

        assert asyncio.run(store.read_conversation_history("conv-missing")) is None
        assert asyncio.run(store.read_conversation_history("conv-hidden")) is None
        assert asyncio.run(store.read_conversation_history("conv-archived")) is None

    def test_should_return_gateway_unavailable_on_storage_os_error(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        class _FailingContext(
            contextlib.AbstractContextManager[hermes_persistence.PersistenceHandle],
        ):
            def __enter__(self) -> hermes_persistence.PersistenceHandle:
                msg = "disk I/O failure"
                raise OSError(msg)

            def __exit__(
                self,
                exc_type: type[BaseException] | None,
                exc_val: BaseException | None,
                exc_tb: object,
            ) -> None:
                del exc_type, exc_val, exc_tb

        def _failing_opener(
            path: pathlib.Path,
        ) -> contextlib.AbstractContextManager[hermes_persistence.PersistenceHandle]:
            del path
            return _FailingContext()

        store = hermes_history_store.HermesHistoryStore(
            tmp_path,
            reader_opener=_failing_opener,
        )

        with pytest.raises(chat_domain.GatewayUnavailableError):
            asyncio.run(store.read_conversation_history("conv-1"))

    def test_should_align_sync_latest_message_id_with_durable_history_after_compaction(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        session = _FakeSession(
            session_id="sess-compact",
            chat_id="conv-compact",
            title="Compacted Thread",
            title_source="user",
            started_at=100.0,
        )
        messages_repo = _FakeMessageRepo(
            {
                "sess-compact": [
                    _FakeRow(
                        id=1,
                        role="user",
                        content="hello 1",
                        timestamp=101.0,
                        visibility="compaction_archived",
                        message_uid="uid-1",
                    ),
                    _FakeRow(
                        id=2,
                        role="assistant",
                        content="reply 1",
                        timestamp=102.0,
                        visibility="compaction_archived",
                        message_uid="uid-2",
                    ),
                    _FakeRow(
                        id=5,
                        role="assistant",
                        content="reply 1",
                        timestamp=102.0,
                        visibility="active",
                        message_uid="uid-2",
                    ),
                ],
            },
        )
        handle = _FakePersistenceHandle(
            _FakeSessionRepo(entries=[_FakeEntry(session=session, last_active=105.0)]),
            messages_repo,
        )
        conv_store = hermes_conversation_store.HermesConversationStore(
            hermes_history_store.HermesHistoryStore(tmp_path),
            reader_opener=_make_opener(handle),
        )

        summaries = asyncio.run(conv_store.list_conversations())

        assert len(summaries) == 1
        assert summaries[0].latest_message_id == 2
        assert summaries[0].latest_message_preview == "reply 1"

    @pytest.mark.parametrize(
        ("name", "mime_type", "expected"),
        [
            ("notes.txt", "text/plain", "notes.txt"),
            ("voice-123.m4a", "audio/mp4", "Voice message"),
        ],
    )
    def test_should_preview_an_upload_without_exposing_its_local_path(
        self, tmp_path: pathlib.Path, name: str, mime_type: str, expected: str
    ) -> None:
        handle = _FakePersistenceHandle(
            _FakeSessionRepo([_FakeEntry(_FakeSession("id", chat_id="thread"))]),
            _FakeMessageRepo(
                {
                    "id": [
                        _FakeRow(
                            1,
                            "user",
                            "[File saved at /private/upload]",
                            platform_message_id="client",
                        ),
                    ]
                }
            ),
        )
        engine = sqlalchemy_db.create_sqlite_engine(tmp_path / "attachments.db")
        try:
            sqlalchemy_db.initialize_schema(engine)
            media = attachment_store.SqlAlchemyAttachmentStore(
                engine, id_factory=lambda: "a" * 32
            )
            asyncio.run(
                media.append(
                    "thread",
                    attachments.user_key("client"),
                    "",
                    (attachments.Upload(name, mime_type, b"input"),),
                )
            )
            store = hermes_conversation_store.HermesConversationStore(
                hermes_history_store.HermesHistoryStore(
                    tmp_path, attachment_store=media
                ),
                reader_opener=_make_opener(handle),
            )

            (summary,) = asyncio.run(store.list_conversations())

            assert summary.latest_message_preview == expected
        finally:
            engine.dispose()

    def test_should_preview_only_visible_text_within_the_character_limit(
        self, tmp_path: pathlib.Path
    ) -> None:
        handle = _FakePersistenceHandle(
            _FakeSessionRepo([_FakeEntry(_FakeSession("id", chat_id="thread"))]),
            _FakeMessageRepo(
                {
                    "id": [
                        _FakeRow(1, "user", "First message"),
                        _FakeRow(2, "assistant", "  Tokyo\n\t" + "東" * 160),
                        _FakeRow(3, "tool", "Internal result"),
                    ]
                }
            ),
        )
        store = hermes_conversation_store.HermesConversationStore(
            hermes_history_store.HermesHistoryStore(tmp_path),
            reader_opener=_make_opener(handle),
        )

        (summary,) = asyncio.run(store.list_conversations())

        assert summary.latest_message_id == 2
        assert summary.latest_message_preview == "Tokyo " + "東" * 153 + "…"

    def test_should_map_reasoning_variants_tool_calls_and_tool_results_from_hermes_rows(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        session = _FakeSession(
            session_id="sess-steps",
            chat_id="conv-steps",
            started_at=100.0,
        )
        messages_repo = _FakeMessageRepo(
            {
                "sess-steps": [
                    _FakeRow(
                        id=1,
                        role="user",
                        content="Find pasta",
                        timestamp=100.0,
                        platform_message_id="c1",
                    ),
                    _FakeRow(
                        id=2,
                        role="assistant",
                        content="Looking up restaurants.",
                        timestamp=101.0,
                        reasoning_content="User wants walkable pasta.",
                        reasoning_details=(
                            '[{"type": "reasoning.summary", '
                            '"summary": "Check Saturday 7:30."}]'
                        ),
                        tool_calls=[
                            {
                                "id": "call_1",
                                "type": "function",
                                "function": {
                                    "name": "web_search",
                                    "arguments": '{"query": "pasta"}',
                                },
                            },
                        ],
                        tool_call_uids='{"call_1": "uid-call-1"}',
                    ),
                    _FakeRow(
                        id=3,
                        role="tool",
                        content={"results": ["Via Tessa"]},
                        timestamp=102.5,
                        tool_call_id="call_1",
                        tool_call_uid="uid-call-1",
                        tool_name="web_search",
                    ),
                    _FakeRow(
                        id=4,
                        role="assistant",
                        content=[
                            {"type": "thinking", "thinking": "Via Tessa is closest."},
                            {"type": "text", "text": "Try Via Tessa!"},
                        ],
                        timestamp=103.0,
                    ),
                ],
            },
        )
        handle = _FakePersistenceHandle(
            _FakeSessionRepo(entries=[_FakeEntry(session=session, last_active=104.0)]),
            messages_repo,
        )
        store = hermes_history_store.HermesHistoryStore(
            tmp_path,
            reader_opener=_make_opener(handle),
        )

        projected = asyncio.run(store.read_conversation_history("conv-steps"))

        assert projected == (
            history.HistoryMessage(
                message_id=1,
                role=chat_domain.MessageRole.USER,
                content="Find pasta",
                timestamp_ms=100_000,
                client_message_id="c1",
            ),
            history.HistoryMessage(
                message_id=4,
                role=chat_domain.MessageRole.ASSISTANT,
                content="Try Via Tessa!",
                timestamp_ms=103_000,
                steps=(
                    activity.ActivityStep(
                        step_id="row-2-reasoning",
                        kind=activity.StepKind.THOUGHT,
                        status=activity.StepStatus.COMPLETED,
                        timestamp_ms=101_000,
                        text="User wants walkable pasta.\n\nCheck Saturday 7:30.",
                    ),
                    activity.ActivityStep(
                        step_id="row-2-interim",
                        kind=activity.StepKind.THOUGHT,
                        status=activity.StepStatus.COMPLETED,
                        timestamp_ms=101_000,
                        text="Looking up restaurants.",
                    ),
                    activity.ActivityStep(
                        step_id="call_1",
                        kind=activity.StepKind.TOOL,
                        status=activity.StepStatus.COMPLETED,
                        timestamp_ms=101_000,
                        duration_ms=1_500,
                        tool_name="web_search",
                        arguments='{"query": "pasta"}',
                        result='{"results": ["Via Tessa"]}',
                    ),
                    activity.ActivityStep(
                        step_id="row-4-reasoning",
                        kind=activity.StepKind.THOUGHT,
                        status=activity.StepStatus.COMPLETED,
                        timestamp_ms=103_000,
                        text="Via Tessa is closest.",
                    ),
                ),
            ),
        )

    def test_should_detect_failed_tool_result_before_truncating_overlong_payload(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        oversized_output = "x" * (activity.MAX_STEP_TEXT_BYTES + 4096)
        raw_json_result = (
            f'{{"output": "{oversized_output}", "exit_code": 1, "error": null}}'
        )
        session = _FakeSession(
            session_id="sess-big-fail",
            chat_id="conv-big-fail",
            started_at=100.0,
        )
        messages_repo = _FakeMessageRepo(
            {
                "sess-big-fail": [
                    _FakeRow(
                        id=1,
                        role="user",
                        content="Run big failing check",
                        timestamp=100.0,
                    ),
                    _FakeRow(
                        id=2,
                        role="assistant",
                        content="",
                        timestamp=101.0,
                        tool_calls=[
                            {
                                "id": "call_big_fail",
                                "type": "function",
                                "function": {
                                    "name": "terminal",
                                    "arguments": '{"command": "check"}',
                                },
                            },
                        ],
                    ),
                    _FakeRow(
                        id=3,
                        role="tool",
                        content=raw_json_result,
                        timestamp=102.0,
                        tool_call_id="call_big_fail",
                        tool_name="terminal",
                    ),
                    _FakeRow(
                        id=4,
                        role="assistant",
                        content="The check failed.",
                        timestamp=103.0,
                    ),
                ],
            },
        )
        handle = _FakePersistenceHandle(
            _FakeSessionRepo(entries=[_FakeEntry(session=session, last_active=104.0)]),
            messages_repo,
        )
        store = hermes_history_store.HermesHistoryStore(
            tmp_path,
            reader_opener=_make_opener(handle),
        )

        projected = asyncio.run(store.read_conversation_history("conv-big-fail"))

        assert projected is not None
        assert len(projected) == 2
        assert len(projected[1].steps) == 1
        step = projected[1].steps[0]
        assert step.status is activity.StepStatus.FAILED
        assert step.error == "exit 1"
        assert step.result is not None
        assert len(step.result.encode("utf-8")) <= activity.MAX_STEP_TEXT_BYTES
        assert step.result.endswith(activity.TRUNCATION_SUFFIX)

    def test_should_detect_hermes_tool_failure_shapes_and_ignore_successes(
        self,
    ) -> None:
        assert hermes_history_store.detect_hermes_tool_result_failure(
            "terminal",
            '{"exit_code": 0, "output": "ok"}',
        ) == (False, None)
        assert hermes_history_store.detect_hermes_tool_result_failure(
            "terminal",
            '{"exit_code": 127, "output": "not found"}',
        ) == (True, "exit 127")
        assert hermes_history_store.detect_hermes_tool_result_failure(
            "terminal",
            '{"exit_code": 1, "error": "Permission denied"}',
        ) == (True, "Permission denied")
        assert hermes_history_store.detect_hermes_tool_result_failure(
            "web_search",
            '{"error": "rate limited"}',
        ) == (True, "rate limited")
        assert hermes_history_store.detect_hermes_tool_result_failure(
            "read_file",
            '{"success": false, "message": "File not found"}',
        ) == (True, "File not found")
        assert hermes_history_store.detect_hermes_tool_result_failure(
            "terminal",
            '{"blocked": true, "user_summary": "Denied by user"}',
        ) == (True, "Denied by user")
        assert hermes_history_store.detect_hermes_tool_result_failure(
            "read_file",
            "plain output",
        ) == (False, None)
