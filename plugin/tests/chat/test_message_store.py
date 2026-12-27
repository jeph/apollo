from __future__ import annotations

import concurrent.futures
import contextlib
import dataclasses
import threading
from typing import TYPE_CHECKING

import pytest

from apollo_plugin.chat import activity, attachments, history, message_store, talk
from apollo_plugin.chat import domain as chat_domain
from apollo_plugin.live import call_context
from apollo_plugin.storage import sqlalchemy_db

if TYPE_CHECKING:
    import pathlib
    from collections.abc import Generator

_USER = call_context.Speaker.USER


@contextlib.contextmanager
def _open_store(path: pathlib.Path) -> Generator[message_store.SqlAlchemyMessageStore]:
    engine = sqlalchemy_db.create_sqlite_engine(path)
    try:
        sqlalchemy_db.initialize_schema(engine, now_ms=lambda: 0)
        yield message_store.SqlAlchemyMessageStore(engine)
    finally:
        engine.dispose()


@pytest.fixture
def store(tmp_path: pathlib.Path) -> Generator[message_store.SqlAlchemyMessageStore]:
    with _open_store(tmp_path / "apollo.db") as messages:
        yield messages


def _reply(text: str, conversation_id: str = "one") -> chat_domain.ChatMessageEvent:
    return chat_domain.ChatMessageEvent(
        conversation_id=conversation_id,
        role=chat_domain.MessageRole.ASSISTANT,
        content=text,
        timestamp_ms=42,
    )


class TestSqlAlchemyMessageStore:
    async def test_should_restore_steering_steps_and_attachment_metadata_after_restart(
        self, tmp_path: pathlib.Path
    ) -> None:
        path = tmp_path / "apollo.db"
        question = chat_domain.ChatMessageEvent(
            conversation_id="one",
            role=chat_domain.MessageRole.USER,
            content="Olá\nline two",
            timestamp_ms=1_700_000_000_001,
            client_message_id="original",
            merged_client_message_ids=("original", "follow-up"),
            steering_lines=(1, 1),
        )
        steps = (
            activity.ActivityStep(
                step_id="step1",
                kind=activity.StepKind.TOOL,
                status=activity.StepStatus.FAILED,
                duration_ms=20,
                tool_name="lookup",
                arguments='{"q":"résumé"}',
                result="[]",
                error="No matches",
            ),
        )
        files = (
            attachments.Attachment(
                "image", "café.png", "image/png", 175, inline_image=True
            ),
            attachments.Attachment("document", "notes.txt", "text/plain", 120),
        )
        with _open_store(path) as messages:
            user = messages.save(question)
            assistant = messages.save(_reply("draft"))
            messages.save(dataclasses.replace(user, steps=(), is_update=True))
            messages.save(
                dataclasses.replace(
                    assistant,
                    content="final",
                    steps=steps,
                    attachments=files,
                    is_update=True,
                )
            )

        expected = (
            history.HistoryMessage(
                message_id=1,
                role=chat_domain.MessageRole.USER,
                content=question.content,
                timestamp_ms=question.timestamp_ms,
                client_message_id="original",
                merged_client_message_ids=("original", "follow-up"),
                steering_lines=(1, 1),
            ),
            history.HistoryMessage(
                message_id=2,
                role=chat_domain.MessageRole.ASSISTANT,
                content="final",
                timestamp_ms=42,
                steps=steps,
                attachments=files,
            ),
        )
        with _open_store(path) as reopened:
            assert reopened.contains_client("original")
            assert reopened.contains_client("follow-up")
            assert reopened.save(question).message_id == user.message_id
            assert await reopened.read_conversation_history("one") == expected
            assert reopened.latest("one") == {"one": expected[1]}

    async def test_should_add_spoken_lines_to_the_newest_message_of_the_chat(
        self, store: message_store.SqlAlchemyMessageStore
    ) -> None:
        asked = talk.SpokenLine(_USER, "Find a train", is_request=True)
        thanks = talk.SpokenLine(_USER, "Obrigado 🚆")
        store.save(_reply("Earlier"))
        store.save(dataclasses.replace(_reply("At 9"), spoken_lines=(asked,)))
        store.save(_reply("Elsewhere", "two"))

        event = store.append_spoken_lines("one", (thanks,))

        assert event == talk.SpokenLinesEvent("one", 2, (asked, thanks))
        saved = await store.read_conversation_history("one")
        assert saved is not None
        assert [(line.content, line.spoken_lines) for line in saved] == [
            ("Earlier", ()),
            ("At 9", (asked, thanks)),
        ]
        assert store.append_spoken_lines("deleted", (thanks,)) is None

    def test_should_hand_out_untold_talk_of_a_chat_once_and_in_order(
        self, store: message_store.SqlAlchemyMessageStore
    ) -> None:
        first, second, other, deleted = (
            talk.SpokenLine(_USER, text) for text in ("Olá 🚆", "Mars?", "Hi", "Bye")
        )
        store.keep_untold_talk("one", (first,))
        store.keep_untold_talk("two", (other,))
        store.keep_untold_talk("one", (second,))
        store.keep_untold_talk("deleted", (deleted,))
        store.delete("deleted")

        assert store.take_untold_talk("one") == (first, second)
        assert store.take_untold_talk("one") == ()
        assert store.take_untold_talk("two") == (other,)
        assert store.take_untold_talk("deleted") == ()

    async def test_should_record_concurrent_retries_once(
        self, store: message_store.SqlAlchemyMessageStore
    ) -> None:
        question = chat_domain.ChatMessageEvent(
            conversation_id="one",
            role=chat_domain.MessageRole.USER,
            content="hello",
            timestamp_ms=123,
            client_message_id="retry",
        )
        barrier = threading.Barrier(2, timeout=3)

        def submit() -> chat_domain.ChatMessageEvent:
            barrier.wait()
            return store.save(question)

        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
            first = pool.submit(submit)
            second = pool.submit(submit)

        assert (
            first.result()
            == second.result()
            == dataclasses.replace(question, message_id=1)
        )
        assert await store.read_conversation_history("one") == (
            history.HistoryMessage(
                1, chat_domain.MessageRole.USER, "hello", 123, client_message_id="retry"
            ),
        )

    async def test_should_delete_only_the_requested_thread_without_recycling_ids(
        self, tmp_path: pathlib.Path
    ) -> None:
        path = tmp_path / "apollo.db"
        with _open_store(path) as messages:
            messages.save(_reply("keep", "two"))
            removed = messages.save(
                chat_domain.ChatMessageEvent(
                    conversation_id="one",
                    role=chat_domain.MessageRole.USER,
                    content="remove",
                    timestamp_ms=30,
                    client_message_id="primary",
                    merged_client_message_ids=("secondary",),
                )
            )
            messages.delete("one")

        with _open_store(path) as reopened:
            assert not reopened.contains_client("primary")
            assert not reopened.contains_client("secondary")
            assert await reopened.read_conversation_history("one") is None
            assert reopened.latest() == {
                "two": history.HistoryMessage(
                    1, chat_domain.MessageRole.ASSISTANT, "keep", 42
                )
            }
            new = reopened.save(_reply("new"))
            assert removed.message_id is not None
            assert new.message_id is not None
            assert new.message_id > removed.message_id
            with pytest.raises(chat_domain.InvalidChatParamsError):
                reopened.save(dataclasses.replace(removed, is_update=True))

    async def test_should_page_by_message_id_and_keep_edits_in_order_across_threads(
        self, store: message_store.SqlAlchemyMessageStore
    ) -> None:
        first = store.save(_reply("first"))
        store.save(_reply("other", "two"))
        store.save(_reply("middle"))
        store.save(_reply("newest"))
        store.save(dataclasses.replace(first, content="edited", is_update=True))
        service = history.HistoryService(store=store)
        role = chat_domain.MessageRole.ASSISTANT
        edited = history.HistoryMessage(1, role, "edited", 42)
        other = history.HistoryMessage(2, role, "other", 42)
        middle = history.HistoryMessage(3, role, "middle", 42)
        newest = history.HistoryMessage(4, role, "newest", 42)

        assert store.latest() == {"one": newest, "two": other}
        assert store.latest("two") == {"two": other}
        assert store.latest("unknown") == {}
        with pytest.raises(chat_domain.InvalidChatParamsError):
            store.save(
                dataclasses.replace(first, conversation_id="two", is_update=True)
            )
        assert await service.get_history(
            history.HistoryRequest("one", limit=2)
        ) == history.HistoryPage(
            (middle, newest),
            has_more=True,
            unchanged=False,
        )
        assert await service.get_history(
            history.HistoryRequest("one", before_id=3, limit=1)
        ) == history.HistoryPage(
            (edited,),
            has_more=False,
            unchanged=False,
        )
        assert await service.get_history(
            history.HistoryRequest("one", after_id=1, limit=1)
        ) == history.HistoryPage(
            (middle,),
            has_more=True,
            unchanged=False,
        )
        assert await store.read_conversation_history("one", after_id=4) == ()
        assert await store.read_conversation_history("unknown", after_id=4) is None
