from __future__ import annotations

import asyncio
import contextlib
import dataclasses
from typing import TYPE_CHECKING

import pytest

from apollo_plugin.chat import domain as chat_domain
from apollo_plugin.chat import message_store, search, search_index
from apollo_plugin.storage import sqlalchemy_db

if TYPE_CHECKING:
    import pathlib
    from collections.abc import Generator


@dataclasses.dataclass(frozen=True)
class _Chats:
    messages: message_store.SqlAlchemyMessageStore
    index: search_index.SqliteMessageIndex

    def say(
        self, conversation_id: str, text: str, *, timestamp_ms: int = 42
    ) -> chat_domain.ChatMessageEvent:
        return self.messages.save(
            chat_domain.ChatMessageEvent(
                conversation_id=conversation_id,
                role=chat_domain.MessageRole.ASSISTANT,
                content=text,
                timestamp_ms=timestamp_ms,
            )
        )

    def page(self, query: str, *, before_id: int | None = None) -> search.SearchPage:
        service = search.SearchService(index=self.index)
        return asyncio.run(service.search(query, before_id=before_id))

    def matches(self, query: str) -> tuple[search.ConversationMatch, ...]:
        return self.page(query).matches

    def found(self, query: str) -> list[str]:
        return [match.conversation_id for match in self.matches(query)]


@contextlib.contextmanager
def _open(path: pathlib.Path) -> Generator[_Chats]:
    engine = sqlalchemy_db.create_sqlite_engine(path)
    try:
        sqlalchemy_db.initialize_schema(engine)
        yield _Chats(
            message_store.SqlAlchemyMessageStore(engine),
            search_index.SqliteMessageIndex(engine),
        )
    finally:
        engine.dispose()


@pytest.fixture
def chats(tmp_path: pathlib.Path) -> Generator[_Chats]:
    with _open(tmp_path / "apollo.db") as opened:
        yield opened


class TestSqliteMessageIndex:
    def test_should_show_each_conversation_once_at_its_newest_match(
        self, chats: _Chats
    ) -> None:
        chats.say("lease", "Your notice period is 30 days.", timestamp_ms=1)
        newest = chats.say("lease", "The notice period is now 60 days.", timestamp_ms=2)
        chats.say("lease", "Anything else?", timestamp_ms=3)
        gym = chats.say(
            "gym", "They want notice, and the period starts May 1.", timestamp_ms=4
        )

        assert chats.matches("notice period") == (
            search.ConversationMatch(
                conversation_id="gym",
                message_id=gym.message_id or 0,
                role=chat_domain.MessageRole.ASSISTANT,
                timestamp_ms=4,
                match_count=1,
                snippet=(
                    search.SnippetPart("They want "),
                    search.SnippetPart("notice", matched=True),
                    search.SnippetPart(", and the "),
                    search.SnippetPart("period", matched=True),
                    search.SnippetPart(" starts May 1."),
                ),
            ),
            search.ConversationMatch(
                conversation_id="lease",
                message_id=newest.message_id or 0,
                role=chat_domain.MessageRole.ASSISTANT,
                timestamp_ms=2,
                match_count=2,
                snippet=(
                    search.SnippetPart("The "),
                    search.SnippetPart("notice period", matched=True),
                    search.SnippetPart(" is now 60 days."),
                ),
            ),
        )

    @pytest.mark.parametrize(
        ("query", "text"),
        [
            ("runn", "Go running on Sunday"),
            ("SUNDAY run", "Go running on Sunday"),
            ("cafe", "Meet at the Café"),
            ("CAFÉ", "Meet at the cafe"),
            ("don't", "I don't know"),
            ("foo_bar", "Call foo_bar() twice"),
            ("C++", "Port it to C++ first"),
            ('"quoted"', "A quoted word"),
            ("a -- b", "a or b"),
            ("NEAR(x", "near x"),
            ("हिन्दी", "यह हिन्दी है"),
            ("番茄", "番茄炒蛋"),
        ],
    )
    def test_should_match_typed_text_against_word_beginnings(
        self, chats: _Chats, query: str, text: str
    ) -> None:
        chats.say("chat", text)

        assert chats.found(query) == ["chat"]

    @pytest.mark.parametrize(
        "query",
        ["", "   ", "--", '"', "*", "🎉", "\0", "unning", "sunday flight"],
    )
    def test_should_find_nothing_without_a_matching_word(
        self, chats: _Chats, query: str
    ) -> None:
        chats.say("chat", 'Go running on Sunday 🎉 -- "now" * ')

        assert chats.found(query) == []

    def test_should_page_through_every_conversation_once(self, chats: _Chats) -> None:
        for round_number in range(2):
            for number in range(search.PAGE_SIZE * 2):
                chats.say(f"chat-{number}", f"needle {round_number}")

        first = chats.page("needle")
        second = chats.page("needle", before_id=first.matches[-1].message_id)

        assert (first.has_more, second.has_more) == (True, False)
        assert [
            match.conversation_id for match in (*first.matches, *second.matches)
        ] == [f"chat-{number}" for number in reversed(range(search.PAGE_SIZE * 2))]
        assert {match.match_count for match in second.matches} == {2}

    def test_should_follow_edits_and_deletions(self, chats: _Chats) -> None:
        draft = chats.say("trip", "Fly to Porto")
        chats.say("work", "Porto office")
        chats.messages.save(
            dataclasses.replace(draft, content="Fly to Lisbon", is_update=True)
        )
        chats.messages.delete("work")

        assert (chats.found("porto"), chats.found("lisbon")) == ([], ["trip"])

    def test_should_index_history_recorded_before_search_existed(
        self, tmp_path: pathlib.Path
    ) -> None:
        engine = sqlalchemy_db.create_sqlite_engine(tmp_path / "apollo.db")
        sqlalchemy_db.initialize_schema(engine)
        message_store.SqlAlchemyMessageStore(engine).save(
            chat_domain.ChatMessageEvent(
                conversation_id="old",
                role=chat_domain.MessageRole.USER,
                content="Where did we park?",
                timestamp_ms=1,
            )
        )
        engine.dispose()

        with _open(tmp_path / "apollo.db") as chats:
            assert chats.found("park") == ["old"]

    def test_should_drop_entries_for_history_lost_to_a_schema_reset(
        self, tmp_path: pathlib.Path
    ) -> None:
        path = tmp_path / "apollo.db"
        with _open(path) as chats:
            chats.say("old", "Fly to Porto")
        engine = sqlalchemy_db.create_sqlite_engine(path)
        sqlalchemy_db.initialize_schema(
            engine, schema_version=sqlalchemy_db.SCHEMA_VERSION + 1
        )
        chats = _Chats(
            message_store.SqlAlchemyMessageStore(engine),
            search_index.SqliteMessageIndex(engine),
        )
        chats.say("new", "Fly to Lisbon")

        found = (chats.found("porto"), chats.found("lisbon"))
        engine.dispose()

        assert found == ([], ["new"])

    def test_should_keep_snippets_short_around_very_long_words(
        self, chats: _Chats
    ) -> None:
        blob = "x" * 70_000
        chats.say("blob", f"{blob} needle {blob}")

        (match,) = chats.matches("needle")

        assert match.snippet == (
            search.SnippetPart(f"{'x' * 159} "),
            search.SnippetPart("needle", matched=True),
            search.SnippetPart(f" {'x' * 159}"),
        )
