from __future__ import annotations

import asyncio
import dataclasses

import pytest

from apollo_plugin.chat import activity, conversations, history, talk
from apollo_plugin.chat import domain as chat_domain
from apollo_plugin.live import call_context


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
        *,
        after_id: int | None = None,
        before_id: int | None = None,
        limit: int | None = None,
    ) -> tuple[history.HistoryMessage, ...] | None:
        messages = self.threads.get(conversation_id)
        if messages is None:
            return None
        if after_id is not None:
            return tuple(msg for msg in messages if msg.message_id > after_id)[:limit]
        if before_id is not None:
            messages = tuple(msg for msg in messages if msg.message_id < before_id)
        return messages[-limit:] if limit is not None else messages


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

    def test_should_match_the_app_for_spoken_lines(self) -> None:
        message = dataclasses.replace(
            _msg(1, chat_domain.MessageRole.USER, "Find a train"),
            spoken_lines=(
                talk.SpokenLine(call_context.Speaker.USER, "Olá!"),
                talk.SpokenLine(call_context.Speaker.VOICE, "Hey 🚆"),
                talk.SpokenLine(
                    call_context.Speaker.USER, "Find a train", is_request=True
                ),
            ),
        )

        assert (
            history.compute_page_fingerprint((message,))
            == "v2:d92338e93062b069f5c04fcd068e7f2a5cc9b13d5927b0120d25c8fe9a1fccf9"
        )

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

    def test_should_invalidate_a_page_when_a_tool_result_changes(self) -> None:
        step = activity.ActivityStep(
            step_id="search",
            kind=activity.StepKind.TOOL,
            status=activity.StepStatus.COMPLETED,
            timestamp_ms=20,
            result="first",
        )
        reply = _msg(1, chat_domain.MessageRole.ASSISTANT, "done")
        initial = dataclasses.replace(reply, steps=(step,))
        updated = dataclasses.replace(
            reply, steps=(dataclasses.replace(step, result="second"),)
        )

        assert history.compute_page_fingerprint(
            (initial,)
        ) != history.compute_page_fingerprint((updated,))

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
