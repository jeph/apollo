from __future__ import annotations

import asyncio
import dataclasses

import pytest

from apollo_plugin.chat import activity, conversations, history
from apollo_plugin.chat import domain as chat_domain


class _InMemoryHistoryStore:
    def __init__(
        self,
        threads: dict[str, tuple[history.HistoryMessage, ...]] | None = None,
    ) -> None:
        self.threads: dict[str, tuple[history.HistoryMessage, ...]] = (
            dict(threads) if threads is not None else {}
        )

    async def read_conversation_history(
        self,
        conversation_id: str,
    ) -> tuple[history.HistoryMessage, ...] | None:
        return self.threads.get(conversation_id)


def _msg(
    message_id: int,
    role: chat_domain.MessageRole,
    content: str,
    *,
    timestamp_ms: int = 1_700_000_000_000,
    client_message_id: str | None = None,
) -> history.HistoryMessage:
    return history.HistoryMessage(
        message_id=message_id,
        role=role,
        content=content,
        timestamp_ms=timestamp_ms + message_id * 1000,
        client_message_id=client_message_id,
    )


class TestComputePageFingerprint:
    def test_should_produce_deterministic_versioned_sha256_digest(self) -> None:
        messages = (
            _msg(1, chat_domain.MessageRole.USER, "Hello 🇵🇹"),
            _msg(2, chat_domain.MessageRole.ASSISTANT, "Olá!\nLine 2"),
        )

        first = history.compute_page_fingerprint(messages)
        second = history.compute_page_fingerprint(messages)

        assert first == second
        assert first.startswith(f"{history.FINGERPRINT_VERSION}:")
        assert len(first) == len(history.FINGERPRINT_VERSION) + 1 + 64

    def test_should_change_on_content_id_role_or_order_change(self) -> None:
        base = (
            _msg(1, chat_domain.MessageRole.USER, "alpha"),
            _msg(2, chat_domain.MessageRole.ASSISTANT, "beta"),
        )
        edited = (
            _msg(1, chat_domain.MessageRole.USER, "alpha!"),
            _msg(2, chat_domain.MessageRole.ASSISTANT, "beta"),
        )
        reid = (
            _msg(1, chat_domain.MessageRole.USER, "alpha"),
            _msg(3, chat_domain.MessageRole.ASSISTANT, "beta"),
        )
        rerole = (
            _msg(1, chat_domain.MessageRole.ASSISTANT, "alpha"),
            _msg(2, chat_domain.MessageRole.ASSISTANT, "beta"),
        )
        swapped = (
            _msg(2, chat_domain.MessageRole.ASSISTANT, "beta"),
            _msg(1, chat_domain.MessageRole.USER, "alpha"),
        )

        base_fp = history.compute_page_fingerprint(base)

        assert history.compute_page_fingerprint(edited) != base_fp
        assert history.compute_page_fingerprint(reid) != base_fp
        assert history.compute_page_fingerprint(rerole) != base_fp
        assert history.compute_page_fingerprint(swapped) != base_fp

    def test_should_ignore_timestamp_and_client_message_id_differences(self) -> None:
        live_cached = (
            history.HistoryMessage(
                message_id=10,
                role=chat_domain.MessageRole.USER,
                content="same text",
                timestamp_ms=1_700_000_000_123,
                client_message_id="client-1",
            ),
        )
        db_persisted = (
            history.HistoryMessage(
                message_id=10,
                role=chat_domain.MessageRole.USER,
                content="same text",
                timestamp_ms=1_700_000_000_999,
                client_message_id=None,
            ),
        )

        assert history.compute_page_fingerprint(
            live_cached,
        ) == history.compute_page_fingerprint(db_persisted)

    def test_should_avoid_delimiter_collisions_across_boundaries(self) -> None:
        one_message = (_msg(1, chat_domain.MessageRole.USER, "a\n2:assistant:1:b"),)
        two_messages = (
            _msg(1, chat_domain.MessageRole.USER, "a"),
            _msg(2, chat_domain.MessageRole.ASSISTANT, "b"),
        )

        assert history.compute_page_fingerprint(
            one_message,
        ) != history.compute_page_fingerprint(two_messages)

    def test_should_fingerprint_empty_page_deterministically(self) -> None:
        empty_fp = history.compute_page_fingerprint(())

        assert empty_fp.startswith(f"{history.FINGERPRINT_VERSION}:")
        assert empty_fp != history.compute_page_fingerprint(
            (_msg(1, chat_domain.MessageRole.USER, ""),),
        )


class TestProjectVisibleHistory:
    @pytest.mark.parametrize("copied_uid", ["new-uid", None])
    def test_should_keep_copied_questions_before_their_replies_after_compression(
        self, copied_uid: str | None
    ) -> None:
        question = history.StoredTranscriptRow(
            row_id=1,
            session_index=0,
            role="user",
            content="Why?",
            timestamp_ms=1000,
            message_uid="original",
            platform_message_id="first",
        )
        reply = history.StoredTranscriptRow(
            row_id=2,
            session_index=0,
            role="assistant",
            content="Because.",
            timestamp_ms=2000,
            message_uid="reply",
        )
        repeated = dataclasses.replace(
            question,
            row_id=3,
            timestamp_ms=3000,
            message_uid="repeated",
            platform_message_id="second",
        )
        rows = (
            question,
            reply,
            repeated,
            dataclasses.replace(
                question, row_id=4, session_index=1, message_uid=copied_uid
            ),
            dataclasses.replace(reply, row_id=5, session_index=1),
            dataclasses.replace(
                repeated, row_id=6, session_index=1, message_uid="another-uid"
            ),
        )

        assert history.project_visible_history(rows) == (
            _msg(
                1,
                chat_domain.MessageRole.USER,
                "Why?",
                timestamp_ms=0,
                client_message_id="first",
            ),
            _msg(2, chat_domain.MessageRole.ASSISTANT, "Because.", timestamp_ms=0),
            _msg(
                3,
                chat_domain.MessageRole.USER,
                "Why?",
                timestamp_ms=0,
                client_message_id="second",
            ),
        )

    def test_should_hide_a_question_rewound_after_its_uid_changed(self) -> None:
        question = history.StoredTranscriptRow(
            row_id=1,
            session_index=0,
            role="user",
            content="Undo this",
            timestamp_ms=1000,
            message_uid="original",
            platform_message_id="client",
        )
        copied = dataclasses.replace(
            question, row_id=2, session_index=1, message_uid="copy"
        )
        rewound = dataclasses.replace(
            copied,
            row_id=3,
            platform_message_id=None,
            visibility=history.RowVisibility.REWOUND,
        )

        assert history.project_visible_history((question, copied, rewound)) == ()

    def test_should_preserve_durable_ids_and_dedupe_across_compaction(self) -> None:
        rows = (
            history.StoredTranscriptRow(
                row_id=1,
                session_index=0,
                role="user",
                content="hello 1",
                timestamp_ms=101_000,
                visibility=history.RowVisibility.COMPACTION_ARCHIVED,
                message_uid="uid-1",
                platform_message_id="c1",
            ),
            history.StoredTranscriptRow(
                row_id=2,
                session_index=0,
                role="assistant",
                content="reply 1",
                timestamp_ms=102_000,
                visibility=history.RowVisibility.COMPACTION_ARCHIVED,
                message_uid="uid-2",
            ),
            history.StoredTranscriptRow(
                row_id=3,
                session_index=0,
                role="user",
                content="hello 2",
                timestamp_ms=103_000,
                visibility=history.RowVisibility.COMPACTION_ARCHIVED,
                message_uid="uid-3",
                platform_message_id="c2",
            ),
            history.StoredTranscriptRow(
                row_id=4,
                session_index=0,
                role="assistant",
                content="reply 2",
                timestamp_ms=104_000,
                visibility=history.RowVisibility.COMPACTION_ARCHIVED,
                message_uid="uid-4",
            ),
            history.StoredTranscriptRow(
                row_id=5,
                session_index=0,
                role="user",
                content="[summary of earlier turns]",
                timestamp_ms=105_000,
                visibility=history.RowVisibility.ACTIVE,
                message_uid="uid-summary",
                compressed_summary=True,
            ),
            history.StoredTranscriptRow(
                row_id=6,
                session_index=0,
                role="user",
                content="hello 2",
                timestamp_ms=103_000,
                visibility=history.RowVisibility.ACTIVE,
                message_uid="uid-3",
            ),
            history.StoredTranscriptRow(
                row_id=7,
                session_index=0,
                role="assistant",
                content="reply 2 updated",
                timestamp_ms=104_000,
                visibility=history.RowVisibility.ACTIVE,
                message_uid="uid-4",
            ),
        )

        result = history.project_visible_history(rows)

        assert result == (
            history.HistoryMessage(
                message_id=1,
                role=chat_domain.MessageRole.USER,
                content="hello 1",
                timestamp_ms=101_000,
                client_message_id="c1",
            ),
            history.HistoryMessage(
                message_id=2,
                role=chat_domain.MessageRole.ASSISTANT,
                content="reply 1",
                timestamp_ms=102_000,
                client_message_id=None,
            ),
            history.HistoryMessage(
                message_id=3,
                role=chat_domain.MessageRole.USER,
                content="hello 2",
                timestamp_ms=103_000,
                client_message_id="c2",
            ),
            history.HistoryMessage(
                message_id=4,
                role=chat_domain.MessageRole.ASSISTANT,
                content="reply 2 updated",
                timestamp_ms=104_000,
                client_message_id=None,
            ),
        )

    def test_should_drop_rewound_messages_even_when_earlier_compacted_copy_exists(
        self,
    ) -> None:
        rows = (
            history.StoredTranscriptRow(
                row_id=1,
                session_index=0,
                role="user",
                content="keep me",
                timestamp_ms=101_000,
                visibility=history.RowVisibility.COMPACTION_ARCHIVED,
                message_uid="uid-1",
            ),
            history.StoredTranscriptRow(
                row_id=2,
                session_index=0,
                role="assistant",
                content="kept reply",
                timestamp_ms=102_000,
                visibility=history.RowVisibility.COMPACTION_ARCHIVED,
                message_uid="uid-2",
            ),
            history.StoredTranscriptRow(
                row_id=3,
                session_index=0,
                role="user",
                content="undo me",
                timestamp_ms=103_000,
                visibility=history.RowVisibility.COMPACTION_ARCHIVED,
                message_uid="uid-3",
            ),
            history.StoredTranscriptRow(
                row_id=4,
                session_index=0,
                role="assistant",
                content="undone reply",
                timestamp_ms=104_000,
                visibility=history.RowVisibility.COMPACTION_ARCHIVED,
                message_uid="uid-4",
            ),
            history.StoredTranscriptRow(
                row_id=6,
                session_index=1,
                role="user",
                content="undo me",
                timestamp_ms=103_000,
                visibility=history.RowVisibility.REWOUND,
                message_uid="uid-3",
            ),
            history.StoredTranscriptRow(
                row_id=7,
                session_index=1,
                role="assistant",
                content="undone reply",
                timestamp_ms=104_000,
                visibility=history.RowVisibility.REWOUND,
                message_uid="uid-4",
            ),
        )

        result = history.project_visible_history(rows)

        assert result == (
            history.HistoryMessage(
                message_id=1,
                role=chat_domain.MessageRole.USER,
                content="keep me",
                timestamp_ms=101_000,
            ),
            history.HistoryMessage(
                message_id=2,
                role=chat_domain.MessageRole.ASSISTANT,
                content="kept reply",
                timestamp_ms=102_000,
            ),
        )

    def test_should_filter_tool_system_hidden_model_only_and_tool_call_rows(
        self,
    ) -> None:
        rows = (
            history.StoredTranscriptRow(
                row_id=1,
                session_index=0,
                role="system",
                content="system prompt",
                timestamp_ms=100_000,
            ),
            history.StoredTranscriptRow(
                row_id=2,
                session_index=0,
                role="user",
                content="What is the weather?",
                timestamp_ms=101_000,
                platform_message_id="c1",
            ),
            history.StoredTranscriptRow(
                row_id=3,
                session_index=0,
                role="assistant",
                content="Checking weather...",
                timestamp_ms=102_000,
                has_tool_calls=True,
            ),
            history.StoredTranscriptRow(
                row_id=4,
                session_index=0,
                role="tool",
                content='{"temp": 72}',
                timestamp_ms=103_000,
            ),
            history.StoredTranscriptRow(
                row_id=5,
                session_index=0,
                role="user",
                content="hidden scaffold",
                timestamp_ms=104_000,
                display_kind="hidden",
            ),
            history.StoredTranscriptRow(
                row_id=6,
                session_index=0,
                role="user",
                content="model only note",
                timestamp_ms=105_000,
                model_only=True,
            ),
            history.StoredTranscriptRow(
                row_id=7,
                session_index=0,
                role="assistant",
                content="",
                timestamp_ms=106_000,
            ),
            history.StoredTranscriptRow(
                row_id=8,
                session_index=0,
                role="assistant",
                content="It is 72F and sunny.",
                timestamp_ms=107_000,
            ),
        )

        result = history.project_visible_history(rows)

        assert result == (
            history.HistoryMessage(
                message_id=2,
                role=chat_domain.MessageRole.USER,
                content="What is the weather?",
                timestamp_ms=101_000,
                client_message_id="c1",
            ),
            history.HistoryMessage(
                message_id=8,
                role=chat_domain.MessageRole.ASSISTANT,
                content="It is 72F and sunny.",
                timestamp_ms=107_000,
                steps=(
                    activity.ActivityStep(
                        step_id="row-3-interim",
                        kind=activity.StepKind.THOUGHT,
                        status=activity.StepStatus.COMPLETED,
                        timestamp_ms=102_000,
                        text="Checking weather...",
                    ),
                ),
            ),
        )

    def test_should_order_messages_across_multiple_sessions_chronologically(
        self,
    ) -> None:
        rows = (
            history.StoredTranscriptRow(
                row_id=10,
                session_index=1,
                role="user",
                content="after /new",
                timestamp_ms=200_000,
            ),
            history.StoredTranscriptRow(
                row_id=1,
                session_index=0,
                role="user",
                content="before /new",
                timestamp_ms=100_000,
            ),
            history.StoredTranscriptRow(
                row_id=2,
                session_index=0,
                role="assistant",
                content="reply before /new",
                timestamp_ms=101_000,
            ),
            history.StoredTranscriptRow(
                row_id=11,
                session_index=1,
                role="assistant",
                content="reply after /new",
                timestamp_ms=201_000,
            ),
        )

        result = history.project_visible_history(rows)

        assert [msg.message_id for msg in result] == [1, 2, 10, 11]


class TestHistoryService:
    def test_should_return_newest_page_and_walk_older_pages_with_before_id(
        self,
    ) -> None:
        messages = tuple(
            _msg(
                idx,
                (
                    chat_domain.MessageRole.USER
                    if idx % 2 == 1
                    else chat_domain.MessageRole.ASSISTANT
                ),
                f"message {idx}",
            )
            for idx in range(1, 8)
        )
        service = history.HistoryService(
            store=_InMemoryHistoryStore({"conv-1": messages}),
        )

        newest = asyncio.run(
            service.get_history(
                history.HistoryRequest(conversation_id="conv-1", limit=3),
            ),
        )
        middle = asyncio.run(
            service.get_history(
                history.HistoryRequest(
                    conversation_id="conv-1",
                    before_id=5,
                    limit=3,
                ),
            ),
        )
        oldest = asyncio.run(
            service.get_history(
                history.HistoryRequest(
                    conversation_id="conv-1",
                    before_id=2,
                    limit=3,
                ),
            ),
        )
        past_start = asyncio.run(
            service.get_history(
                history.HistoryRequest(
                    conversation_id="conv-1",
                    before_id=1,
                    limit=3,
                ),
            ),
        )

        assert newest == history.HistoryPage(
            conversation_id="conv-1",
            messages=messages[4:7],
            has_more=True,
            unchanged=False,
            fingerprint=history.compute_page_fingerprint(messages[4:7]),
        )
        assert middle == history.HistoryPage(
            conversation_id="conv-1",
            messages=messages[1:4],
            has_more=True,
            unchanged=False,
            fingerprint=history.compute_page_fingerprint(messages[1:4]),
        )
        assert oldest == history.HistoryPage(
            conversation_id="conv-1",
            messages=messages[0:1],
            has_more=False,
            unchanged=False,
            fingerprint=history.compute_page_fingerprint(messages[0:1]),
        )
        assert past_start == history.HistoryPage(
            conversation_id="conv-1",
            messages=(),
            has_more=False,
            unchanged=False,
            fingerprint=history.compute_page_fingerprint(()),
        )

    def test_should_return_unchanged_true_when_page_fingerprint_matches(self) -> None:
        messages = (
            _msg(1, chat_domain.MessageRole.USER, "first"),
            _msg(2, chat_domain.MessageRole.ASSISTANT, "second"),
            _msg(3, chat_domain.MessageRole.USER, "third"),
            _msg(4, chat_domain.MessageRole.ASSISTANT, "fourth"),
        )
        service = history.HistoryService(
            store=_InMemoryHistoryStore({"conv-1": messages}),
        )
        newest_fp = history.compute_page_fingerprint(messages[2:4])

        matched = asyncio.run(
            service.get_history(
                history.HistoryRequest(
                    conversation_id="conv-1",
                    limit=2,
                    fingerprint=newest_fp,
                ),
            ),
        )

        assert matched == history.HistoryPage(
            conversation_id="conv-1",
            messages=(),
            has_more=True,
            unchanged=True,
            fingerprint=newest_fp,
        )

    def test_should_return_fresh_page_when_fingerprint_mismatches_after_edit_or_undo(
        self,
    ) -> None:
        initial = (
            _msg(1, chat_domain.MessageRole.USER, "first"),
            _msg(2, chat_domain.MessageRole.ASSISTANT, "second"),
            _msg(3, chat_domain.MessageRole.USER, "undone"),
        )
        cached_fp = history.compute_page_fingerprint(initial)
        store = _InMemoryHistoryStore({"conv-1": initial[:2]})
        service = history.HistoryService(store=store)

        after_undo = asyncio.run(
            service.get_history(
                history.HistoryRequest(
                    conversation_id="conv-1",
                    limit=50,
                    fingerprint=cached_fp,
                ),
            ),
        )
        assert after_undo == history.HistoryPage(
            conversation_id="conv-1",
            messages=initial[:2],
            has_more=False,
            unchanged=False,
            fingerprint=history.compute_page_fingerprint(initial[:2]),
        )

        store.threads["conv-1"] = ()
        after_full_undo = asyncio.run(
            service.get_history(
                history.HistoryRequest(
                    conversation_id="conv-1",
                    limit=50,
                    fingerprint=after_undo.fingerprint,
                ),
            ),
        )
        assert after_full_undo == history.HistoryPage(
            conversation_id="conv-1",
            messages=(),
            has_more=False,
            unchanged=False,
            fingerprint=history.compute_page_fingerprint(()),
        )

        empty_match = asyncio.run(
            service.get_history(
                history.HistoryRequest(
                    conversation_id="conv-1",
                    limit=50,
                    fingerprint=after_full_undo.fingerprint,
                ),
            ),
        )
        assert empty_match.unchanged is True
        assert empty_match.messages == ()

    def test_should_sync_deltas_after_id_in_chronological_batches(self) -> None:
        messages = tuple(
            _msg(idx, chat_domain.MessageRole.USER, f"msg-{idx}")
            for idx in (2, 5, 8, 12, 20)
        )
        service = history.HistoryService(
            store=_InMemoryHistoryStore({"conv-1": messages}),
        )

        batch_one = asyncio.run(
            service.get_history(
                history.HistoryRequest(
                    conversation_id="conv-1",
                    after_id=5,
                    limit=2,
                ),
            ),
        )
        batch_two = asyncio.run(
            service.get_history(
                history.HistoryRequest(
                    conversation_id="conv-1",
                    after_id=12,
                    limit=2,
                ),
            ),
        )
        caught_up = asyncio.run(
            service.get_history(
                history.HistoryRequest(
                    conversation_id="conv-1",
                    after_id=20,
                    limit=2,
                ),
            ),
        )
        from_zero = asyncio.run(
            service.get_history(
                history.HistoryRequest(
                    conversation_id="conv-1",
                    after_id=0,
                    limit=50,
                ),
            ),
        )

        assert batch_one == history.HistoryPage(
            conversation_id="conv-1",
            messages=(messages[2], messages[3]),
            has_more=True,
            unchanged=False,
            fingerprint=history.compute_page_fingerprint((messages[2], messages[3])),
        )
        assert batch_two == history.HistoryPage(
            conversation_id="conv-1",
            messages=(messages[4],),
            has_more=False,
            unchanged=False,
            fingerprint=history.compute_page_fingerprint((messages[4],)),
        )
        assert caught_up.messages == ()
        assert caught_up.has_more is False
        assert from_zero.messages == messages
        assert from_zero.has_more is False

    def test_should_raise_not_found_when_conversation_does_not_exist(self) -> None:
        service = history.HistoryService(store=_InMemoryHistoryStore())

        with pytest.raises(conversations.ConversationNotFoundError):
            asyncio.run(
                service.get_history(
                    history.HistoryRequest(conversation_id="conv-missing"),
                ),
            )

    @pytest.mark.parametrize(
        "bad_request",
        [
            history.HistoryRequest(conversation_id=""),
            history.HistoryRequest(conversation_id="bad id!"),
            history.HistoryRequest(conversation_id="conv-1", after_id=-1),
            history.HistoryRequest(conversation_id="conv-1", before_id=0),
            history.HistoryRequest(conversation_id="conv-1", before_id=-5),
            history.HistoryRequest(conversation_id="conv-1", limit=0),
            history.HistoryRequest(
                conversation_id="conv-1",
                limit=history.MAX_HISTORY_PAGE_SIZE + 1,
            ),
            history.HistoryRequest(
                conversation_id="conv-1",
                after_id=1,
                before_id=10,
            ),
            history.HistoryRequest(
                conversation_id="conv-1",
                after_id=1,
                fingerprint="v1:abc",
            ),
            history.HistoryRequest(conversation_id="conv-1", fingerprint="   "),
            history.HistoryRequest(
                conversation_id="conv-1",
                fingerprint="x" * (history.MAX_FINGERPRINT_LENGTH + 1),
            ),
            history.HistoryRequest(
                conversation_id="conv-1",
                fingerprint="v1:abc\x00def",
            ),
        ],
    )
    def test_should_reject_invalid_history_request_parameters(
        self,
        bad_request: history.HistoryRequest,
    ) -> None:
        service = history.HistoryService(
            store=_InMemoryHistoryStore({"conv-1": ()}),
        )

        with pytest.raises(chat_domain.InvalidChatParamsError):
            asyncio.run(service.get_history(bad_request))


class TestHistoryStepReconstruction:
    def test_should_rebuild_reasoning_interim_and_parallel_tool_steps_on_final_reply(
        self,
    ) -> None:
        rows = (
            history.StoredTranscriptRow(
                row_id=1,
                session_index=0,
                role="user",
                content="Find pasta for Saturday",
                timestamp_ms=100_000,
                platform_message_id="c1",
            ),
            history.StoredTranscriptRow(
                row_id=2,
                session_index=0,
                role="assistant",
                content="Searching nearby spots.",
                timestamp_ms=101_000,
                has_tool_calls=True,
                reasoning="Four people, Saturday 7:30.",
                tool_calls=(
                    activity.ToolCallRecord(
                        tool_name="web_search",
                        call_id="call-1",
                        arguments='{"query": "pasta"}',
                    ),
                ),
            ),
            history.StoredTranscriptRow(
                row_id=3,
                session_index=0,
                role="tool",
                content='{"results": ["Via Tessa"]}',
                timestamp_ms=102_800,
                tool_call_id="call-1",
                tool_name="web_search",
            ),
            history.StoredTranscriptRow(
                row_id=4,
                session_index=0,
                role="assistant",
                content="",
                timestamp_ms=103_000,
                has_tool_calls=True,
                tool_calls=(
                    activity.ToolCallRecord(
                        tool_name="calendar",
                        call_id="call-2",
                        arguments='{"date": "2026-12-12"}',
                    ),
                    activity.ToolCallRecord(
                        tool_name="terminal",
                        call_id="call-3",
                        arguments='{"command": "false"}',
                    ),
                ),
            ),
            history.StoredTranscriptRow(
                row_id=5,
                session_index=0,
                role="tool",
                content='{"free": true}',
                timestamp_ms=103_600,
                tool_call_id="call-2",
                tool_name="calendar",
            ),
            history.StoredTranscriptRow(
                row_id=6,
                session_index=0,
                role="tool",
                content='{"exit_code": 1}',
                timestamp_ms=104_100,
                tool_call_id="call-3",
                tool_name="terminal",
                tool_failed=True,
                tool_error="exit 1",
            ),
            history.StoredTranscriptRow(
                row_id=7,
                session_index=0,
                role="assistant",
                content="Try Via Tessa at 7:30.",
                timestamp_ms=105_000,
                reasoning="Rank by walk time.",
            ),
        )

        projected = history.project_visible_history(rows)

        assert projected == (
            history.HistoryMessage(
                message_id=1,
                role=chat_domain.MessageRole.USER,
                content="Find pasta for Saturday",
                timestamp_ms=100_000,
                client_message_id="c1",
            ),
            history.HistoryMessage(
                message_id=7,
                role=chat_domain.MessageRole.ASSISTANT,
                content="Try Via Tessa at 7:30.",
                timestamp_ms=105_000,
                steps=(
                    activity.ActivityStep(
                        step_id="row-2-reasoning",
                        kind=activity.StepKind.THOUGHT,
                        status=activity.StepStatus.COMPLETED,
                        timestamp_ms=101_000,
                        text="Four people, Saturday 7:30.",
                    ),
                    activity.ActivityStep(
                        step_id="row-2-interim",
                        kind=activity.StepKind.THOUGHT,
                        status=activity.StepStatus.COMPLETED,
                        timestamp_ms=101_000,
                        text="Searching nearby spots.",
                    ),
                    activity.ActivityStep(
                        step_id="call-1",
                        kind=activity.StepKind.TOOL,
                        status=activity.StepStatus.COMPLETED,
                        timestamp_ms=101_000,
                        duration_ms=1_800,
                        tool_name="web_search",
                        arguments='{"query": "pasta"}',
                        result='{"results": ["Via Tessa"]}',
                    ),
                    activity.ActivityStep(
                        step_id="call-2",
                        kind=activity.StepKind.TOOL,
                        status=activity.StepStatus.COMPLETED,
                        timestamp_ms=103_000,
                        duration_ms=600,
                        tool_name="calendar",
                        arguments='{"date": "2026-12-12"}',
                        result='{"free": true}',
                    ),
                    activity.ActivityStep(
                        step_id="call-3",
                        kind=activity.StepKind.TOOL,
                        status=activity.StepStatus.FAILED,
                        timestamp_ms=103_000,
                        duration_ms=1_100,
                        tool_name="terminal",
                        arguments='{"command": "false"}',
                        result='{"exit_code": 1}',
                        error="exit 1",
                    ),
                    activity.ActivityStep(
                        step_id="row-7-reasoning",
                        kind=activity.StepKind.THOUGHT,
                        status=activity.StepStatus.COMPLETED,
                        timestamp_ms=105_000,
                        text="Rank by walk time.",
                    ),
                ),
            ),
        )

    def test_should_not_leak_abandoned_turn_steps_or_rewound_steps_into_next_turn(
        self,
    ) -> None:
        rows = (
            history.StoredTranscriptRow(
                row_id=1,
                session_index=0,
                role="user",
                content="Aborted question",
                timestamp_ms=100_000,
            ),
            history.StoredTranscriptRow(
                row_id=2,
                session_index=0,
                role="assistant",
                content="",
                timestamp_ms=101_000,
                has_tool_calls=True,
                tool_calls=(
                    activity.ToolCallRecord(
                        tool_name="web_search",
                        call_id="aborted-call",
                    ),
                ),
            ),
            history.StoredTranscriptRow(
                row_id=3,
                session_index=0,
                role="user",
                content="Fresh question",
                timestamp_ms=102_000,
            ),
            history.StoredTranscriptRow(
                row_id=4,
                session_index=0,
                role="assistant",
                content="",
                timestamp_ms=103_000,
                visibility=history.RowVisibility.REWOUND,
                has_tool_calls=True,
                tool_calls=(
                    activity.ToolCallRecord(
                        tool_name="terminal",
                        call_id="rewound-call",
                    ),
                ),
            ),
            history.StoredTranscriptRow(
                row_id=5,
                session_index=0,
                role="assistant",
                content="Direct answer.",
                timestamp_ms=104_000,
            ),
        )

        projected = history.project_visible_history(rows)

        assert [msg.message_id for msg in projected] == [1, 3, 5]
        assert projected[2].steps == ()

    def test_should_deduplicate_steps_across_compaction_and_hash_steps_in_fingerprint(
        self,
    ) -> None:
        rows = (
            history.StoredTranscriptRow(
                row_id=1,
                session_index=0,
                role="user",
                content="Check disk",
                timestamp_ms=100_000,
                visibility=history.RowVisibility.COMPACTION_ARCHIVED,
                message_uid="uid-u1",
            ),
            history.StoredTranscriptRow(
                row_id=2,
                session_index=0,
                role="assistant",
                content="",
                timestamp_ms=101_000,
                visibility=history.RowVisibility.COMPACTION_ARCHIVED,
                message_uid="uid-tc1",
                has_tool_calls=True,
                reasoning="Checking free space.",
                tool_calls=(
                    activity.ToolCallRecord(
                        tool_name="terminal",
                        call_id="call-df",
                        arguments='{"command": "df -h"}',
                    ),
                ),
            ),
            history.StoredTranscriptRow(
                row_id=3,
                session_index=0,
                role="tool",
                content='{"exit_code": 0, "output": "50%"}',
                timestamp_ms=101_500,
                visibility=history.RowVisibility.COMPACTION_ARCHIVED,
                message_uid="uid-tr1",
                tool_call_id="call-df",
                tool_name="terminal",
            ),
            history.StoredTranscriptRow(
                row_id=4,
                session_index=0,
                role="assistant",
                content="Disk is 50% full.",
                timestamp_ms=102_000,
                visibility=history.RowVisibility.COMPACTION_ARCHIVED,
                message_uid="uid-a1",
            ),
            history.StoredTranscriptRow(
                row_id=20,
                session_index=1,
                role="assistant",
                content="",
                timestamp_ms=101_000,
                visibility=history.RowVisibility.ACTIVE,
                message_uid="uid-tc1",
                has_tool_calls=True,
                tool_calls=(
                    activity.ToolCallRecord(
                        tool_name="terminal",
                        call_id="call-df",
                        arguments='{"command": "df -h"}',
                    ),
                ),
            ),
            history.StoredTranscriptRow(
                row_id=21,
                session_index=1,
                role="tool",
                content='{"exit_code": 0, "output": "50%"}',
                timestamp_ms=101_500,
                visibility=history.RowVisibility.ACTIVE,
                message_uid="uid-tr1",
                tool_call_id="call-df",
                tool_name="terminal",
            ),
            history.StoredTranscriptRow(
                row_id=22,
                session_index=1,
                role="assistant",
                content="Disk is 50% full.",
                timestamp_ms=102_000,
                visibility=history.RowVisibility.ACTIVE,
                message_uid="uid-a1",
            ),
        )

        projected = history.project_visible_history(rows)

        assert len(projected) == 2
        assert len(projected[1].steps) == 2
        assert projected[1].steps[0].text == "Checking free space."
        assert projected[1].steps[1].step_id == "call-df"
        assert projected[1].steps[1].result == '{"exit_code": 0, "output": "50%"}'

        without_steps = (
            projected[0],
            history.HistoryMessage(
                message_id=projected[1].message_id,
                role=projected[1].role,
                content=projected[1].content,
                timestamp_ms=projected[1].timestamp_ms,
            ),
        )
        assert history.compute_page_fingerprint(
            projected,
        ) != history.compute_page_fingerprint(without_steps)
