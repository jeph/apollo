from __future__ import annotations

from apollo_fake_llm.completions import domain


class FakeClock:
    def __init__(self, timestamp: int) -> None:
        self._timestamp = timestamp

    def now_unix_seconds(self) -> int:
        return self._timestamp


class FakeIdGenerator:
    def __init__(self, prefix: str = "cmp") -> None:
        self._prefix = prefix
        self._count = 0

    def next_completion_id(self) -> str:
        self._count += 1
        return f"{self._prefix}-{self._count}"


class TestSplitChunks:
    def test_should_return_empty_tuple_for_empty_text(self) -> None:
        actual = domain.split_chunks("", chunk_size=4)

        assert actual == ()

    def test_should_return_whole_text_when_chunk_size_is_non_positive(self) -> None:
        actual = domain.split_chunks("hello world", chunk_size=0)

        assert actual == ("hello world",)

    def test_should_split_text_into_fixed_size_chunks(self) -> None:
        actual = domain.split_chunks("abcdefg", chunk_size=3)

        assert actual == ("abc", "def", "g")


class TestCompletionEngine:
    def test_should_return_default_reply_and_record_request_when_queue_is_empty(
        self,
    ) -> None:
        engine = domain.CompletionEngine(
            clock=FakeClock(1_700_000_000),
            id_generator=FakeIdGenerator("id"),
        )
        request = domain.CompletionRequest(
            model="fake-gpt",
            messages=(domain.ChatMessage(role="user", content="Ping"),),
            stream=False,
        )
        expected = domain.CompletionResult(
            completion_id="id-1",
            created=1_700_000_000,
            model="fake-gpt",
            reply=domain.DEFAULT_REPLY,
        )

        actual = engine.handle(request)

        assert actual == expected
        assert engine.recorded_requests() == (request,)

    def test_should_return_queued_replies_in_fifo_order(self) -> None:
        engine = domain.CompletionEngine(
            clock=FakeClock(1_700_000_010),
            id_generator=FakeIdGenerator("id"),
        )
        first_reply = domain.ScriptedReply(
            content="First",
            reasoning_content="Thinking...",
        )
        second_reply = domain.ScriptedReply(
            tool_calls=(
                domain.ToolCallSpec(
                    id="call-1",
                    name="terminal",
                    arguments='{"command":"ls"}',
                ),
            ),
            finish_reason="tool_calls",
        )
        queued_count = engine.enqueue((first_reply, second_reply))
        request = domain.CompletionRequest(
            model="fake-gpt",
            messages=(domain.ChatMessage(role="user", content="Run"),),
            stream=True,
        )
        expected_first = domain.CompletionResult(
            completion_id="id-1",
            created=1_700_000_010,
            model="fake-gpt",
            reply=first_reply,
        )
        expected_second = domain.CompletionResult(
            completion_id="id-2",
            created=1_700_000_010,
            model="fake-gpt",
            reply=second_reply,
        )

        actual_first = engine.handle(request)
        actual_second = engine.handle(request)

        assert queued_count == 2
        assert actual_first == expected_first
        assert actual_second == expected_second

    def test_should_clear_queued_replies_and_recorded_requests_on_reset(self) -> None:
        engine = domain.CompletionEngine(
            clock=FakeClock(1_700_000_020),
            id_generator=FakeIdGenerator("id"),
        )
        engine.enqueue((domain.ScriptedReply(content="Queued"),))
        request = domain.CompletionRequest(
            model="fake-gpt",
            messages=(domain.ChatMessage(role="user", content="Hi"),),
            stream=False,
        )
        engine.handle(request)

        engine.reset()
        actual = engine.handle(request)

        expected = domain.CompletionResult(
            completion_id="id-2",
            created=1_700_000_020,
            model="fake-gpt",
            reply=domain.DEFAULT_REPLY,
        )
        assert actual == expected
        assert engine.recorded_requests() == (request,)
