from __future__ import annotations

import asyncio
import contextlib
import dataclasses
from typing import TYPE_CHECKING

import pytest
from tests.chat import hermes_store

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


class TestHermesHistoryStore:
    def test_should_exclude_lcm_context_from_history_live_messages_and_previews(
        self, tmp_path: pathlib.Path
    ) -> None:
        summary = (
            "[Recent Summary (d0, node 74)]\n## Active Context\nEarlier chat\n"
            "[Expand for details: ]"
        )
        rows = [
            hermes_store.Row(1, "user", summary, platform_message_id="client"),
            hermes_store.Row(2, "user", summary),
            hermes_store.Row(3, "assistant", "Here is the answer"),
            hermes_store.Row(
                4,
                "assistant",
                "[Session Arc Summary (d1, node 75)]\nEarlier turns\n"
                f"[Expand for details: notes]\n\n---\n\n{summary}",
            ),
        ]
        handle = hermes_store.Handle(
            hermes_store.Sessions(
                [hermes_store.Entry(hermes_store.Session("id", chat_id="trip"))]
            ),
            hermes_store.Messages({"id": rows}),
        )
        persistence = hermes_store.persistence(hermes_store.opener(handle))
        store = hermes_history_store.HermesHistoryStore(
            tmp_path, persistence=persistence
        )
        reader = hermes_transcript_adapter.HermesTranscriptReader(
            tmp_path,
            persistence=persistence,
        )
        conversations = hermes_conversation_store.HermesConversationStore(store)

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
            hermes_store.Row(1, "user", quote),
            hermes_store.Row(2, "user", summary, display_kind="steer"),
            hermes_store.Row(3, "user", question),
            hermes_store.Row(
                4, "user", summary, visibility=history.RowVisibility.COMPACTION_ARCHIVED
            ),
            hermes_store.Row(
                5,
                "user",
                "[Current user objective preserved from compacted history]\n"
                f"Plan a trip\n\n---\n\n{summary}",
            ),
            hermes_store.Row(
                6,
                "user",
                "[Depth-3 Summary (d3, node 90)]\nTrip\n[Expand for details: ]",
            ),
        ]
        handle = hermes_store.Handle(
            hermes_store.Sessions(
                [hermes_store.Entry(hermes_store.Session("id", chat_id="trip"))]
            ),
            hermes_store.Messages({"id": rows}),
        )
        store = hermes_history_store.HermesHistoryStore(
            tmp_path, persistence=hermes_store.persistence(hermes_store.opener(handle))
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
        rows = [hermes_store.Row(10, "assistant", "Same answer")]
        handle = hermes_store.Handle(
            hermes_store.Sessions(
                [hermes_store.Entry(hermes_store.Session("session", chat_id="trip"))]
            ),
            hermes_store.Messages({"session": rows}),
        )
        persistence = hermes_store.persistence(hermes_store.opener(handle))
        reader = hermes_transcript_adapter.HermesTranscriptReader(
            tmp_path,
            persistence=persistence,
        )
        baseline = asyncio.run(reader.latest_message_id("trip"))
        rows.append(
            hermes_store.Row(11, "user", "Check 東京", platform_message_id="client")
        )
        for batch in range(10):
            calls = [
                {"id": f"call-{batch}-{index}", "name": "lookup"}
                for index in range(4 if batch < 7 else 3)
            ]
            rows.append(
                hermes_store.Row(10 + len(rows), "assistant", "", tool_calls=calls)
            )
            for call in calls:
                rows.append(
                    hermes_store.Row(
                        10 + len(rows), "tool", "found", tool_call_id=call["id"]
                    )
                )
        rows.append(
            hermes_store.Row(59, "assistant", "Same answer", reasoning="Checked")
        )

        live = asyncio.run(reader.find_recent_messages("trip", after_id=baseline))
        store = hermes_history_store.HermesHistoryStore(
            tmp_path, persistence=persistence
        )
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
            hermes_store.Row(
                1,
                "assistant",
                "Checking",
                tool_calls=[{"id": "lookup", "name": "search"}],
            ),
            hermes_store.Row(
                2,
                "user",
                "[OUT-OF-BAND USER MESSAGE]\n"
                f"{origin.format(message_id='one')}Direct\n東京\n"
                f"{origin.format(message_id='two')}After noon\n"
                "[/OUT-OF-BAND USER MESSAGE]",
                display_kind="steer",
            ),
            hermes_store.Row(
                3,
                "assistant",
                "Filtering",
                tool_calls=[{"id": "filter", "name": "filter"}],
            ),
            hermes_store.Row(4, "tool", "direct flights", tool_call_id="filter"),
            hermes_store.Row(5, "assistant", "Booked"),
            hermes_store.Row(6, "user", f"{origin.format(message_id='late')}Refund"),
        ]
        handle = hermes_store.Handle(
            hermes_store.Sessions(
                [hermes_store.Entry(hermes_store.Session("id", chat_id="trip"))]
            ),
            hermes_store.Messages({"id": rows}),
        )
        store = hermes_history_store.HermesHistoryStore(
            tmp_path, persistence=hermes_store.persistence(hermes_store.opener(handle))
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
        session = hermes_store.Session("id", chat_id="thread")
        handle = hermes_store.Handle(
            hermes_store.Sessions([hermes_store.Entry(session)]),
            hermes_store.Messages(
                {
                    "id": [
                        hermes_store.Row(
                            1,
                            "user",
                            "[File saved at /private/upload]",
                            platform_message_id="client",
                        ),
                        hermes_store.Row(
                            2, "assistant", "Ready\nMEDIA:/private/report.txt"
                        ),
                        hermes_store.Row(3, "assistant", "Blocked\nMEDIA:/etc/passwd"),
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
                tmp_path,
                persistence=hermes_store.persistence(hermes_store.opener(handle)),
                attachment_store=media,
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
    ) -> None:
        s1 = hermes_store.Session(
            session_id="sess-1",
            chat_id="conv-alpha",
            session_key="agent:main:apollo:dm:conv-alpha",
            end_reason="compression",
            started_at=100.0,
        )
        s2 = hermes_store.Session(
            session_id="sess-2",
            chat_id="conv-alpha",
            session_key="agent:main:apollo:dm:conv-alpha",
            parent_session_id="sess-1",
            end_reason="session_reset",
            started_at=200.0,
        )
        s3 = hermes_store.Session(
            session_id="sess-3",
            chat_id="conv-alpha",
            session_key="agent:main:apollo:dm:conv-alpha",
            parent_session_id="sess-2",
            started_at=300.0,
        )
        sessions_repo = hermes_store.Sessions(
            entries=[hermes_store.Entry(session=s3, last_active=350.0)],
            by_key={"agent:main:apollo:dm:conv-alpha": [s3, s1, s2]},
        )
        messages_repo = hermes_store.Messages(
            {
                "sess-1": [
                    hermes_store.Row(
                        id=1,
                        role="user",
                        content="early question",
                        timestamp=101.0,
                        visibility=history.RowVisibility.COMPACTION_ARCHIVED,
                        message_uid="uid-1",
                        platform_message_id="c1",
                    ),
                    hermes_store.Row(
                        id=2,
                        role="assistant",
                        content=[{"type": "text", "text": "early answer"}],
                        timestamp=102.0,
                        visibility=history.RowVisibility.COMPACTION_ARCHIVED,
                        message_uid="uid-2",
                    ),
                    hermes_store.Row(
                        id=3,
                        role="user",
                        content="will be undone",
                        timestamp=103.0,
                        visibility=history.RowVisibility.COMPACTION_ARCHIVED,
                        message_uid="uid-3",
                    ),
                ],
                "sess-2": [
                    hermes_store.Row(
                        id=4,
                        role="user",
                        content="[compaction summary]",
                        timestamp=201.0,
                        compressed_summary=True,
                    ),
                    hermes_store.Row(
                        id=5,
                        role="user",
                        content="will be undone",
                        timestamp=103.0,
                        visibility=history.RowVisibility.REWOUND,
                        message_uid="uid-3",
                    ),
                    hermes_store.Row(
                        id=6,
                        role="user",
                        content="second era",
                        timestamp=202.0,
                        message_uid="uid-4",
                        platform_message_id="c2",
                    ),
                    hermes_store.Row(
                        id=7,
                        role="assistant",
                        content="calling tool",
                        timestamp=203.0,
                        tool_calls=[{"id": "t1"}],
                    ),
                    hermes_store.Row(
                        id=8,
                        role="tool",
                        content="tool output",
                        timestamp=204.0,
                    ),
                    hermes_store.Row(
                        id=9,
                        role="assistant",
                        content="second era reply",
                        timestamp=205.0,
                        message_uid="uid-5",
                    ),
                ],
                "sess-3": [
                    hermes_store.Row(
                        id=10,
                        role="user",
                        content="after /new reset",
                        timestamp=301.0,
                        message_uid="uid-6",
                        platform_message_id="c3",
                    ),
                    hermes_store.Row(
                        id=11,
                        role="assistant",
                        content="fresh reply",
                        timestamp=302.0,
                        message_uid="uid-7",
                    ),
                ],
            },
        )
        handle = hermes_store.Handle(sessions_repo, messages_repo)
        store = hermes_history_store.HermesHistoryStore(
            tmp_path,
            persistence=hermes_store.persistence(hermes_store.opener(handle)),
        )

        result = asyncio.run(store.read_conversation_history("conv-alpha"))

        assert messages_repo.snapshot_entered == 1
        assert [call[0] for call in messages_repo.read_calls] == [
            "sess-1",
            "sess-2",
            "sess-3",
        ]
        assert all(
            call[1] == (hermes_store.TranscriptRead(view="all"),)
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

    def test_should_include_archived_parent_messages_and_skip_rewound_rows(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        parent = hermes_store.Session(
            session_id="sess-parent",
            source="apollo",
            end_reason="compression",
            started_at=50.0,
        )
        child = hermes_store.Session(
            session_id="sess-child",
            chat_id="conv-parent-chain",
            parent_session_id="sess-parent",
            started_at=100.0,
        )
        sessions_repo = hermes_store.Sessions(
            entries=[hermes_store.Entry(session=child)],
            by_id={"sess-parent": parent, "sess-child": child},
        )
        messages_repo = hermes_store.Messages(
            {
                "sess-parent": [
                    hermes_store.Row(
                        id=1,
                        role="user",
                        content="archived parent message",
                        timestamp=51.0,
                        visibility=history.RowVisibility.COMPACTION_ARCHIVED,
                        message_uid="uid-1",
                    ),
                    hermes_store.Row(
                        id=2,
                        role="user",
                        content="rewound parent message",
                        timestamp=52.0,
                        visibility=history.RowVisibility.REWOUND,
                        message_uid="uid-2",
                    ),
                ],
                "sess-child": [
                    hermes_store.Row(
                        id=3,
                        role="user",
                        content="hidden via metadata",
                        timestamp=101.0,
                        display_metadata={"model_only": True},
                    ),
                    hermes_store.Row(
                        id=4,
                        role="assistant",
                        content="visible answer",
                        timestamp=102.0,
                    ),
                ],
            },
        )
        handle = hermes_store.Handle(sessions_repo, messages_repo)
        store = hermes_history_store.HermesHistoryStore(
            tmp_path,
            persistence=hermes_store.persistence(hermes_store.opener(handle)),
        )

        result = asyncio.run(store.read_conversation_history("conv-parent-chain"))

        assert result == (
            history.HistoryMessage(
                message_id=1,
                role=chat_domain.MessageRole.USER,
                content="archived parent message",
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
        hidden = hermes_store.Session(
            session_id="sess-hidden",
            chat_id="conv-hidden",
            hidden=True,
        )
        archived = hermes_store.Session(
            session_id="sess-archived",
            chat_id="conv-archived",
            archived=True,
        )
        handle = hermes_store.Handle(
            hermes_store.Sessions(
                entries=[
                    hermes_store.Entry(session=hidden),
                    hermes_store.Entry(session=archived),
                ],
            ),
            hermes_store.Messages({}),
        )
        store = hermes_history_store.HermesHistoryStore(
            tmp_path,
            persistence=hermes_store.persistence(hermes_store.opener(handle)),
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
            persistence=hermes_store.persistence(_failing_opener),
        )

        with pytest.raises(chat_domain.GatewayUnavailableError):
            asyncio.run(store.read_conversation_history("conv-1"))

    def test_should_align_sync_latest_message_id_with_durable_history_after_compaction(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        session = hermes_store.Session(
            session_id="sess-compact",
            chat_id="conv-compact",
            title="Compacted Thread",
            title_source="user",
            started_at=100.0,
        )
        messages_repo = hermes_store.Messages(
            {
                "sess-compact": [
                    hermes_store.Row(
                        id=1,
                        role="user",
                        content="hello 1",
                        timestamp=101.0,
                        visibility=history.RowVisibility.COMPACTION_ARCHIVED,
                        message_uid="uid-1",
                    ),
                    hermes_store.Row(
                        id=2,
                        role="assistant",
                        content="reply 1",
                        timestamp=102.0,
                        visibility=history.RowVisibility.COMPACTION_ARCHIVED,
                        message_uid="uid-2",
                    ),
                    hermes_store.Row(
                        id=5,
                        role="assistant",
                        content="reply 1",
                        timestamp=102.0,
                        message_uid="uid-2",
                    ),
                ],
            },
        )
        handle = hermes_store.Handle(
            hermes_store.Sessions(
                entries=[hermes_store.Entry(session=session, last_active=105.0)]
            ),
            messages_repo,
        )
        conv_store = hermes_conversation_store.HermesConversationStore(
            hermes_history_store.HermesHistoryStore(
                tmp_path,
                persistence=hermes_store.persistence(hermes_store.opener(handle)),
            ),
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
        handle = hermes_store.Handle(
            hermes_store.Sessions(
                [hermes_store.Entry(hermes_store.Session("id", chat_id="thread"))]
            ),
            hermes_store.Messages(
                {
                    "id": [
                        hermes_store.Row(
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
                    tmp_path,
                    attachment_store=media,
                    persistence=hermes_store.persistence(hermes_store.opener(handle)),
                ),
            )

            (summary,) = asyncio.run(store.list_conversations())

            assert summary.latest_message_preview == expected
        finally:
            engine.dispose()

    def test_should_preview_only_visible_text_within_the_character_limit(
        self, tmp_path: pathlib.Path
    ) -> None:
        handle = hermes_store.Handle(
            hermes_store.Sessions(
                [hermes_store.Entry(hermes_store.Session("id", chat_id="thread"))]
            ),
            hermes_store.Messages(
                {
                    "id": [
                        hermes_store.Row(1, "user", "First message"),
                        hermes_store.Row(2, "assistant", "  Tokyo\n\t" + "東" * 160),
                        hermes_store.Row(3, "tool", "Internal result"),
                    ]
                }
            ),
        )
        store = hermes_conversation_store.HermesConversationStore(
            hermes_history_store.HermesHistoryStore(
                tmp_path,
                persistence=hermes_store.persistence(hermes_store.opener(handle)),
            ),
        )

        (summary,) = asyncio.run(store.list_conversations())

        assert summary.latest_message_id == 2
        assert summary.latest_message_preview == "Tokyo " + "東" * 153 + "…"

    def test_should_map_reasoning_variants_tool_calls_and_tool_results_from_hermes_rows(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        session = hermes_store.Session(
            session_id="sess-steps",
            chat_id="conv-steps",
            started_at=100.0,
        )
        messages_repo = hermes_store.Messages(
            {
                "sess-steps": [
                    hermes_store.Row(
                        id=1,
                        role="user",
                        content="Find pasta",
                        timestamp=100.0,
                        platform_message_id="c1",
                    ),
                    hermes_store.Row(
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
                    hermes_store.Row(
                        id=3,
                        role="tool",
                        content={"results": ["Via Tessa"]},
                        timestamp=102.5,
                        tool_call_id="call_1",
                        tool_call_uid="uid-call-1",
                        tool_name="web_search",
                    ),
                    hermes_store.Row(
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
        handle = hermes_store.Handle(
            hermes_store.Sessions(
                entries=[hermes_store.Entry(session=session, last_active=104.0)]
            ),
            messages_repo,
        )
        store = hermes_history_store.HermesHistoryStore(
            tmp_path,
            persistence=hermes_store.persistence(hermes_store.opener(handle)),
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
        session = hermes_store.Session(
            session_id="sess-big-fail",
            chat_id="conv-big-fail",
            started_at=100.0,
        )
        messages_repo = hermes_store.Messages(
            {
                "sess-big-fail": [
                    hermes_store.Row(
                        id=1,
                        role="user",
                        content="Run big failing check",
                        timestamp=100.0,
                    ),
                    hermes_store.Row(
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
                    hermes_store.Row(
                        id=3,
                        role="tool",
                        content=raw_json_result,
                        timestamp=102.0,
                        tool_call_id="call_big_fail",
                        tool_name="terminal",
                    ),
                    hermes_store.Row(
                        id=4,
                        role="assistant",
                        content="The check failed.",
                        timestamp=103.0,
                    ),
                ],
            },
        )
        handle = hermes_store.Handle(
            hermes_store.Sessions(
                entries=[hermes_store.Entry(session=session, last_active=104.0)]
            ),
            messages_repo,
        )
        store = hermes_history_store.HermesHistoryStore(
            tmp_path,
            persistence=hermes_store.persistence(hermes_store.opener(handle)),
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
