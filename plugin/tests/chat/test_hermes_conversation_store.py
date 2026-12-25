from __future__ import annotations

import asyncio
import dataclasses
import sys
import types
from typing import TYPE_CHECKING, Never

import pytest
from tests.chat import hermes_store

from apollo_plugin.chat import (
    attachments,
    conversations,
    hermes_conversation_store,
    message_store,
)
from apollo_plugin.chat import domain as chat_domain
from apollo_plugin.storage import sqlalchemy_db

if TYPE_CHECKING:
    import pathlib
    from collections.abc import Iterator


_FAKE_TITLE_CONFLICT_CLS = type("TitleConflict", (Exception,), {})
_FAKE_SESSION_WRITE_GUARDED_CLS = type("SessionWriteGuarded", (Exception,), {})


@pytest.fixture
def messages(tmp_path: pathlib.Path) -> Iterator[message_store.SqlAlchemyMessageStore]:
    engine = sqlalchemy_db.create_sqlite_engine(tmp_path / "apollo.db")
    try:
        sqlalchemy_db.initialize_schema(engine)
        yield message_store.SqlAlchemyMessageStore(engine)
    finally:
        engine.dispose()


def _missing_database(home: pathlib.Path) -> Never:
    raise FileNotFoundError(home / "state.db")


def _reply(
    conversation_id: str, text: str, timestamp_ms: int = 1_700_000_100_000
) -> chat_domain.ChatMessageEvent:
    return chat_domain.ChatMessageEvent(
        conversation_id=conversation_id,
        role=chat_domain.MessageRole.ASSISTANT,
        content=text,
        timestamp_ms=timestamp_ms,
    )


class TestHermesConversationStore:
    def test_should_order_apollo_chats_by_message_activity_and_use_visible_titles(
        self, tmp_path: pathlib.Path, messages: message_store.SqlAlchemyMessageStore
    ) -> None:
        sessions = hermes_store.Sessions(
            [
                hermes_store.Entry(hermes_store.Session("unused", chat_id="ghost")),
                hermes_store.Entry(
                    hermes_store.Session(
                        "hidden", chat_id="new", title="Hidden", hidden=True
                    )
                ),
                hermes_store.Entry(
                    hermes_store.Session(
                        "archived", chat_id="new", title="Archived", archived=True
                    )
                ),
                hermes_store.Entry(
                    hermes_store.Session(
                        "new-tip",
                        chat_id="new",
                        title="Café",
                        title_source=conversations.TitleSource.DERIVED,
                    )
                ),
                hermes_store.Entry(
                    hermes_store.Session("prior", chat_id="new", title="Prior title")
                ),
                hermes_store.Entry(
                    hermes_store.Session(
                        "old-tip",
                        chat_id="old",
                        title="Older chat",
                        title_source=conversations.TitleSource.LLM,
                    ),
                    last_active=1_700_000_900.0,
                ),
            ]
        )
        adapter = hermes_conversation_store.HermesConversationStore(
            tmp_path, persistence=hermes_store.persistence(sessions), messages=messages
        )
        messages.save(_reply("new", "Superseded"))
        new = messages.save(_reply("new", "  First\n second  ", 1_700_000_500_000))
        old = messages.save(_reply("old", "Older message"))

        summaries = asyncio.run(adapter.list_conversations())

        assert summaries == (
            conversations.ConversationSummary(
                conversation_id="new",
                title="Café",
                title_source=conversations.TitleSource.DERIVED,
                latest_message_id=new.message_id,
                latest_message_preview="First second",
                created_at_ms=1_700_000_000_000,
                updated_at_ms=1_700_000_500_000,
            ),
            conversations.ConversationSummary(
                conversation_id="old",
                title="Older chat",
                title_source=conversations.TitleSource.LLM,
                latest_message_id=old.message_id,
                latest_message_preview="Older message",
                created_at_ms=1_700_000_000_000,
                updated_at_ms=1_700_000_100_000,
            ),
        )

    def test_should_ignore_hermes_sessions_without_any_apollo_messages(
        self, tmp_path: pathlib.Path, messages: message_store.SqlAlchemyMessageStore
    ) -> None:
        session = hermes_store.Session("sess", chat_id="ghost", title="Original")
        sessions = hermes_store.Sessions([hermes_store.Entry(session)])
        adapter = hermes_conversation_store.HermesConversationStore(
            tmp_path, persistence=hermes_store.persistence(sessions), messages=messages
        )

        assert asyncio.run(adapter.get_conversation("ghost")) is None
        with pytest.raises(conversations.ConversationNotFoundError):
            asyncio.run(adapter.rename_conversation("ghost", "Changed"))
        assert not asyncio.run(adapter.delete_conversation("ghost"))
        assert sessions.get("sess") == hermes_store.Session(
            "sess", chat_id="ghost", title="Original"
        )

    def test_should_omit_message_details_while_polling_titles(
        self, tmp_path: pathlib.Path, messages: message_store.SqlAlchemyMessageStore
    ) -> None:
        session = hermes_store.Session(
            "sess-1",
            chat_id="conv-1",
            title="Dinner",
            title_source=conversations.TitleSource.LLM,
        )
        sessions = hermes_store.Sessions([hermes_store.Entry(session)])
        adapter = hermes_conversation_store.HermesConversationStore(
            tmp_path, persistence=hermes_store.persistence(sessions), messages=messages
        )
        messages.save(_reply("conv-1", "Dinner is booked"))

        metadata = asyncio.run(
            adapter.get_conversation("conv-1", include_history=False)
        )

        assert metadata == conversations.ConversationSummary(
            conversation_id="conv-1",
            title="Dinner",
            title_source=conversations.TitleSource.LLM,
            latest_message_id=None,
            created_at_ms=1_700_000_000_000,
            updated_at_ms=1_700_000_100_000,
        )

    @pytest.mark.parametrize(
        ("name", "mime", "expected"),
        [
            ("voice-123.m4a", "audio/mp4", "Voice message"),
            ("report.pdf", "application/pdf", "report.pdf"),
        ],
    )
    def test_should_preview_attachments_without_a_hermes_session(
        self,
        tmp_path: pathlib.Path,
        messages: message_store.SqlAlchemyMessageStore,
        name: str,
        mime: str,
        expected: str,
    ) -> None:
        adapter = hermes_conversation_store.HermesConversationStore(
            tmp_path,
            persistence=hermes_store.persistence(hermes_store.Sessions([])),
            messages=messages,
        )
        saved = messages.save(
            chat_domain.ChatMessageEvent(
                conversation_id="files",
                role=chat_domain.MessageRole.USER,
                client_message_id="client-1",
                content="",
                timestamp_ms=1234,
                attachments=(attachments.Attachment("file-1", name, mime, 512),),
            )
        )

        summary = asyncio.run(adapter.get_conversation("files"))

        assert summary == conversations.ConversationSummary(
            conversation_id="files",
            title=None,
            title_source=None,
            latest_message_id=saved.message_id,
            latest_message_preview=expected,
            created_at_ms=1234,
            updated_at_ms=1234,
        )

    @pytest.mark.parametrize("missing_database", [True, False])
    def test_should_list_and_delete_a_chat_without_a_hermes_session(
        self,
        tmp_path: pathlib.Path,
        messages: message_store.SqlAlchemyMessageStore,
        *,
        missing_database: bool,
    ) -> None:
        persistence = hermes_store.persistence(hermes_store.Sessions([]))
        if missing_database:
            persistence = dataclasses.replace(
                persistence, reader=_missing_database, writer=_missing_database
            )
        cleaned_routes: list[tuple[str, ...]] = []
        adapter = hermes_conversation_store.HermesConversationStore(
            tmp_path,
            persistence=persistence,
            messages=messages,
            route_cleaner=lambda ids: cleaned_routes.append(tuple(ids)),
        )
        saved = messages.save(_reply("local", "Unsent to Hermes", 1234))
        expected = conversations.ConversationSummary(
            conversation_id="local",
            title=None,
            title_source=None,
            latest_message_id=saved.message_id,
            latest_message_preview="Unsent to Hermes",
            created_at_ms=1234,
            updated_at_ms=1234,
        )

        assert asyncio.run(adapter.list_conversations()) == (expected,)
        assert asyncio.run(adapter.delete_conversation("local"))
        assert asyncio.run(messages.read_conversation_history("local")) is None
        assert cleaned_routes == []
        assert not asyncio.run(adapter.delete_conversation("local"))

    def test_should_rename_a_session_without_changing_its_apollo_preview(
        self, tmp_path: pathlib.Path, messages: message_store.SqlAlchemyMessageStore
    ) -> None:
        session = hermes_store.Session(
            "sess-1",
            chat_id="conv-1",
            title="Original",
            title_source=conversations.TitleSource.DERIVED,
        )
        sessions = hermes_store.Sessions([hermes_store.Entry(session)])
        adapter = hermes_conversation_store.HermesConversationStore(
            tmp_path, persistence=hermes_store.persistence(sessions), messages=messages
        )
        saved = messages.save(_reply("conv-1", "Latest"))

        renamed = asyncio.run(adapter.rename_conversation("conv-1", "Renamed Thread"))

        assert renamed == conversations.ConversationSummary(
            conversation_id="conv-1",
            title="Renamed Thread",
            title_source=conversations.TitleSource.USER,
            latest_message_id=saved.message_id,
            latest_message_preview="Latest",
            created_at_ms=1_700_000_000_000,
            updated_at_ms=1_700_000_100_000,
        )
        assert asyncio.run(adapter.get_conversation("conv-1")) == renamed

    def test_should_translate_title_conflicts_and_invalid_titles(
        self, tmp_path: pathlib.Path, messages: message_store.SqlAlchemyMessageStore
    ) -> None:
        session = hermes_store.Session("sess-1", chat_id="conv-1")
        sessions = hermes_store.Sessions([hermes_store.Entry(session)])
        adapter = hermes_conversation_store.HermesConversationStore(
            tmp_path, persistence=hermes_store.persistence(sessions), messages=messages
        )
        messages.save(_reply("conv-1", "Latest"))

        sessions.rename_error = _FAKE_TITLE_CONFLICT_CLS("already used")
        with pytest.raises(conversations.ConversationConflictError):
            asyncio.run(adapter.rename_conversation("conv-1", "Duplicate"))

        sessions.rename_error = ValueError("too long")
        with pytest.raises(chat_domain.InvalidChatParamsError):
            asyncio.run(adapter.rename_conversation("conv-1", "Too Long"))

    def test_should_preserve_messages_on_conflict_then_delete_sessions_and_routes(
        self,
        tmp_path: pathlib.Path,
        messages: message_store.SqlAlchemyMessageStore,
        monkeypatch: pytest.MonkeyPatch,
    ) -> None:
        cleanups: list[tuple[pathlib.Path, tuple[str, ...], dict[str, object]]] = []

        def after_sessions_removed(
            _store: object,
            home: pathlib.Path,
            removed_ids: tuple[str, ...],
            **details: object,
        ) -> None:
            cleanups.append((home, removed_ids, details))

        retention = types.ModuleType("session_retention")
        vars(retention).update(after_sessions_removed=after_sessions_removed)
        monkeypatch.setitem(sys.modules, retention.__name__, retention)
        tip = hermes_store.Session(
            "tip", chat_id="conv-del", session_key="key", parent_session_id="parent"
        )
        parent = hermes_store.Session("parent", end_reason="compression", started_at=1)
        older = hermes_store.Session("older", session_key="key", started_at=2)
        sessions = hermes_store.Sessions(
            [hermes_store.Entry(tip)], related=[parent, older]
        )
        cleaned_routes: list[tuple[str, ...]] = []
        adapter = hermes_conversation_store.HermesConversationStore(
            tmp_path,
            persistence=hermes_store.persistence(sessions, media=tmp_path / "media"),
            messages=messages,
            route_cleaner=lambda ids: cleaned_routes.append(tuple(ids)),
        )
        messages.save(_reply("conv-del", "First"))
        messages.save(_reply("conv-del", "Second"))
        messages.save(_reply("other", "Keep"))
        original = messages.latest()

        sessions.delete_error = _FAKE_SESSION_WRITE_GUARDED_CLS("active turn")
        with pytest.raises(conversations.ConversationConflictError):
            asyncio.run(adapter.delete_conversation("conv-del"))
        assert messages.latest() == original
        assert cleaned_routes == []

        sessions.delete_error = FileNotFoundError("missing session resource")
        with pytest.raises(chat_domain.GatewayUnavailableError):
            asyncio.run(adapter.delete_conversation("conv-del"))
        assert messages.latest() == original
        assert cleaned_routes == []

        sessions.delete_error = None
        assert asyncio.run(adapter.delete_conversation("conv-del"))
        assert sessions.delete_calls == [
            ("parent", True, True, str(tmp_path / "media")),
            ("older", True, True, str(tmp_path / "media")),
            ("tip", True, True, str(tmp_path / "media")),
        ]
        assert cleanups == [
            (
                tmp_path,
                ("parent", "older", "tip"),
                {
                    "reason": "delete",
                    "primary": "tip",
                    "sessions_dir": tmp_path / "sessions",
                },
            )
        ]
        assert cleaned_routes == [("parent", "older", "tip")]
        assert messages.latest() == {"other": original["other"]}
