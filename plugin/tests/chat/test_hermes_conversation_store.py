from __future__ import annotations

import dataclasses
import sys
import types
from typing import TYPE_CHECKING, Never, TypeAlias

import pytest
from tests.chat import hermes_store, stubs

from apollo_plugin.chat import (
    attachments,
    conversations,
    hermes_conversation_store,
    message_store,
    talk,
)
from apollo_plugin.chat import domain as chat_domain
from apollo_plugin.live import call_context

if TYPE_CHECKING:
    import pathlib

    import sqlalchemy

    _Cleanup: TypeAlias = tuple[pathlib.Path, tuple[str, ...], dict[str, object]]


_FAKE_TITLE_CONFLICT_CLS = type("TitleConflict", (Exception,), {})


@pytest.fixture
def cleanups(monkeypatch: pytest.MonkeyPatch) -> list[_Cleanup]:
    calls: list[_Cleanup] = []

    def after_sessions_removed(
        _store: object,
        home: pathlib.Path,
        removed_ids: tuple[str, ...],
        **details: object,
    ) -> None:
        calls.append((home, removed_ids, details))

    retention = types.ModuleType("session_retention")
    vars(retention).update(after_sessions_removed=after_sessions_removed)
    monkeypatch.setitem(sys.modules, retention.__name__, retention)
    return calls


@pytest.fixture
def messages(engine: sqlalchemy.Engine) -> message_store.SqlAlchemyMessageStore:
    return message_store.SqlAlchemyMessageStore(engine)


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


_ASKED = talk.SpokenLine(call_context.Speaker.USER, "Which platform?", is_request=True)
_ANSWERED = talk.SpokenLine(call_context.Speaker.VOICE, "Platform 4.")
_THANKED = talk.SpokenLine(call_context.Speaker.USER, "Obrigado 🚆")


class TestHermesConversationStore:
    async def test_should_order_apollo_chats_by_message_activity_and_use_visible_titles(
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
                        title_source=hermes_store.TitleSource.DERIVED,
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
                        title_source=hermes_store.TitleSource.LLM,
                    ),
                    last_active=1_700_000_900.0,
                ),
            ]
        )
        adapter = hermes_conversation_store.HermesConversationStore(
            tmp_path,
            persistence=hermes_store.persistence(sessions),
            messages=messages,
            route_cleaner=stubs.UNUSED,
        )
        messages.save(_reply("new", "Superseded"))
        new = messages.save(_reply("new", "  First\n second  ", 1_700_000_500_000))
        old = messages.save(_reply("old", "Older message"))
        assert new.message_id is not None
        assert old.message_id is not None

        summaries = await adapter.list_conversations()

        assert summaries == (
            conversations.ConversationSummary(
                conversation_id="new",
                title="Café",
                is_title_final=False,
                latest_message_id=new.message_id,
                latest_message_preview="First second",
                updated_at_ms=1_700_000_500_000,
            ),
            conversations.ConversationSummary(
                conversation_id="old",
                title="Older chat",
                is_title_final=True,
                latest_message_id=old.message_id,
                latest_message_preview="Older message",
                updated_at_ms=1_700_000_100_000,
            ),
        )

    async def test_should_list_and_delete_a_call_that_hermes_knows_nothing_of(
        self, tmp_path: pathlib.Path, messages: message_store.SqlAlchemyMessageStore
    ) -> None:
        adapter = hermes_conversation_store.HermesConversationStore(
            tmp_path,
            persistence=hermes_store.persistence(hermes_store.Sessions([])),
            messages=messages,
            route_cleaner=stubs.UNUSED,
        )
        messages.save(
            chat_domain.ChatMessageEvent(
                conversation_id="call",
                role=chat_domain.MessageRole.USER,
                content="",
                timestamp_ms=1,
                spoken_lines=(
                    talk.SpokenLine(call_context.Speaker.VOICE, "Hey!"),
                    talk.SpokenLine(call_context.Speaker.USER, "How  far\nis Mars?"),
                    talk.SpokenLine(call_context.Speaker.VOICE, "It  depends."),
                    talk.SpokenLine(call_context.Speaker.USER, "Thanks"),
                ),
            )
        )

        [summary] = await adapter.list_conversations()

        assert (summary.title, summary.latest_message_preview) == (
            "How far is Mars?",
            "It depends.",
        )
        assert await adapter.delete_conversation("call")
        assert await adapter.list_conversations() == ()

    async def test_should_not_name_a_call_when_the_titles_cannot_be_read(
        self, tmp_path: pathlib.Path, messages: message_store.SqlAlchemyMessageStore
    ) -> None:
        def fail(_home: pathlib.Path) -> Never:
            msg = "disk is busy"
            raise PermissionError(msg)

        adapter = hermes_conversation_store.HermesConversationStore(
            tmp_path,
            persistence=dataclasses.replace(
                hermes_store.persistence(hermes_store.Sessions([])), reader=fail
            ),
            messages=messages,
            route_cleaner=stubs.UNUSED,
        )
        messages.save(
            dataclasses.replace(_reply("call", ""), spoken_lines=(_THANKED, _ANSWERED))
        )

        [summary] = await adapter.list_conversations()

        assert (summary.title, summary.latest_message_preview) == (None, "Platform 4.")

    async def test_should_keep_the_title_of_a_call_that_goes_on_in_another_message(
        self, tmp_path: pathlib.Path, messages: message_store.SqlAlchemyMessageStore
    ) -> None:
        adapter = hermes_conversation_store.HermesConversationStore(
            tmp_path,
            persistence=hermes_store.persistence(hermes_store.Sessions([])),
            messages=messages,
            route_cleaner=stubs.UNUSED,
        )
        opening = f"{'🚀' * 99} Mars"
        for text in (opening, "Yeah"):
            messages.save(
                chat_domain.ChatMessageEvent(
                    conversation_id="call",
                    role=chat_domain.MessageRole.USER,
                    content="",
                    timestamp_ms=1,
                    spoken_lines=(talk.SpokenLine(call_context.Speaker.USER, text),),
                )
            )

        [summary] = await adapter.list_conversations()

        assert (summary.title, summary.latest_message_preview) == (
            f"{'🚀' * 99}…",
            "Yeah",
        )

    @pytest.mark.parametrize(
        ("lines", "expected"),
        [
            ((_ASKED,), "At 9"),
            ((_ASKED, _ANSWERED), "Platform 4."),
            ((_ASKED, _ANSWERED, _THANKED), "Platform 4."),
            ((_ANSWERED, _ASKED), "At 9"),
            ((_THANKED,), "At 9"),
        ],
    )
    async def test_should_preview_what_the_voice_said_since_the_last_request(
        self,
        tmp_path: pathlib.Path,
        messages: message_store.SqlAlchemyMessageStore,
        lines: tuple[talk.SpokenLine, ...],
        expected: str,
    ) -> None:
        adapter = hermes_conversation_store.HermesConversationStore(
            tmp_path,
            persistence=hermes_store.persistence(hermes_store.Sessions([])),
            messages=messages,
            route_cleaner=stubs.UNUSED,
        )
        messages.save(dataclasses.replace(_reply("trip", "At 9"), spoken_lines=lines))

        [summary] = await adapter.list_conversations()

        assert (summary.title, summary.latest_message_preview) == (None, expected)

    async def test_should_ignore_hermes_sessions_without_any_apollo_messages(
        self, tmp_path: pathlib.Path, messages: message_store.SqlAlchemyMessageStore
    ) -> None:
        session = hermes_store.Session("sess", chat_id="ghost", title="Original")
        sessions = hermes_store.Sessions([hermes_store.Entry(session)])
        adapter = hermes_conversation_store.HermesConversationStore(
            tmp_path,
            persistence=hermes_store.persistence(sessions),
            messages=messages,
            route_cleaner=stubs.UNUSED,
        )

        assert await adapter.get_conversation("ghost") is None
        with pytest.raises(conversations.ConversationNotFoundError):
            await adapter.rename_conversation("ghost", "Changed")
        assert not await adapter.delete_conversation("ghost")
        assert sessions.get("sess") == hermes_store.Session(
            "sess", chat_id="ghost", title="Original"
        )

    @pytest.mark.parametrize(
        ("name", "mime", "expected"),
        [
            ("voice-123.m4a", "audio/mp4", "Voice message"),
            ("report.pdf", "application/pdf", "report.pdf"),
        ],
    )
    async def test_should_preview_attachments_without_a_hermes_session(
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
            route_cleaner=stubs.UNUSED,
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
        assert saved.message_id is not None

        summary = await adapter.get_conversation("files")

        assert summary == conversations.ConversationSummary(
            conversation_id="files",
            title=None,
            is_title_final=False,
            latest_message_id=saved.message_id,
            latest_message_preview=expected,
            updated_at_ms=1234,
        )

    @pytest.mark.parametrize("missing_database", [True, False])
    async def test_should_list_and_delete_a_chat_without_a_hermes_session(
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
        assert saved.message_id is not None
        expected = conversations.ConversationSummary(
            conversation_id="local",
            title=None,
            is_title_final=False,
            latest_message_id=saved.message_id,
            latest_message_preview="Unsent to Hermes",
            updated_at_ms=1234,
        )

        assert await adapter.list_conversations() == (expected,)
        assert await adapter.delete_conversation("local")
        assert await messages.read_conversation_history("local") is None
        assert cleaned_routes == []
        assert not await adapter.delete_conversation("local")

    async def test_should_rename_a_session_without_changing_its_apollo_preview(
        self, tmp_path: pathlib.Path, messages: message_store.SqlAlchemyMessageStore
    ) -> None:
        session = hermes_store.Session(
            "sess-1",
            chat_id="conv-1",
            title="Original",
            title_source=hermes_store.TitleSource.DERIVED,
        )
        sessions = hermes_store.Sessions([hermes_store.Entry(session)])
        adapter = hermes_conversation_store.HermesConversationStore(
            tmp_path,
            persistence=hermes_store.persistence(sessions),
            messages=messages,
            route_cleaner=stubs.UNUSED,
        )
        saved = messages.save(_reply("conv-1", "Latest"))
        assert saved.message_id is not None

        renamed = await adapter.rename_conversation("conv-1", "Renamed Thread")

        assert renamed == conversations.ConversationSummary(
            conversation_id="conv-1",
            title="Renamed Thread",
            is_title_final=True,
            latest_message_id=saved.message_id,
            latest_message_preview="Latest",
            updated_at_ms=1_700_000_100_000,
        )
        assert await adapter.get_conversation("conv-1") == renamed

    async def test_should_translate_title_conflicts_and_invalid_titles(
        self, tmp_path: pathlib.Path, messages: message_store.SqlAlchemyMessageStore
    ) -> None:
        session = hermes_store.Session("sess-1", chat_id="conv-1")
        sessions = hermes_store.Sessions([hermes_store.Entry(session)])
        adapter = hermes_conversation_store.HermesConversationStore(
            tmp_path,
            persistence=hermes_store.persistence(sessions),
            messages=messages,
            route_cleaner=stubs.UNUSED,
        )
        messages.save(_reply("conv-1", "Latest"))

        sessions.rename_error = _FAKE_TITLE_CONFLICT_CLS("already used")
        with pytest.raises(conversations.ConversationConflictError):
            await adapter.rename_conversation("conv-1", "Duplicate")

        sessions.rename_error = ValueError("too long")
        with pytest.raises(chat_domain.InvalidChatParamsError):
            await adapter.rename_conversation("conv-1", "Too Long")

    async def test_should_keep_the_chat_until_hermes_lets_go_of_its_session(
        self,
        tmp_path: pathlib.Path,
        messages: message_store.SqlAlchemyMessageStore,
        cleanups: list[_Cleanup],
    ) -> None:
        tip = hermes_store.Session("tip", chat_id="conv-busy", session_key="key")
        older = hermes_store.Session("older", session_key="key", started_at=1)
        sessions = hermes_store.Sessions([hermes_store.Entry(tip)], related=[older])
        sessions.guarded = {"tip"}
        cleaned_routes: list[tuple[str, ...]] = []
        adapter = hermes_conversation_store.HermesConversationStore(
            tmp_path,
            persistence=hermes_store.persistence(sessions),
            messages=messages,
            route_cleaner=lambda ids: cleaned_routes.append(tuple(ids)),
        )
        messages.save(_reply("conv-busy", "Keep"))
        original = messages.latest()

        with pytest.raises(conversations.ConversationConflictError):
            await adapter.delete_conversation("conv-busy")
        assert messages.latest() == original
        assert sessions.get("tip") == tip
        assert cleaned_routes == [("older",)]

        sessions.guarded = set()
        assert await adapter.delete_conversation("conv-busy")
        assert messages.latest() == {}
        assert sessions.get("tip") is None
        assert cleaned_routes == [("older",), ("tip",)]
        assert [removed for _, removed, _ in cleanups] == cleaned_routes

    async def test_should_delete_a_chat_whose_only_unfinished_turn_was_lost(
        self, tmp_path: pathlib.Path, messages: message_store.SqlAlchemyMessageStore
    ) -> None:
        session = hermes_store.Session("lost", chat_id="conv-lost")
        sessions = hermes_store.Sessions([hermes_store.Entry(session)])
        sessions.admissions["lost"] = (
            hermes_store.Admission("unknown"),
            hermes_store.Admission("queued"),
        )
        adapter = hermes_conversation_store.HermesConversationStore(
            tmp_path,
            persistence=hermes_store.persistence(sessions),
            messages=messages,
            route_cleaner=stubs.UNUSED,
        )
        messages.save(_reply("conv-lost", "Latest"))

        assert await adapter.delete_conversation("conv-lost")
        assert messages.latest() == {}

    @pytest.mark.parametrize("status", ["queued", "started"])
    async def test_should_keep_a_chat_with_live_work_beside_a_lost_turn(
        self,
        tmp_path: pathlib.Path,
        messages: message_store.SqlAlchemyMessageStore,
        status: str,
    ) -> None:
        tip = hermes_store.Session("tip", chat_id="conv-live", session_key="key")
        lost = hermes_store.Session("lost", session_key="key", started_at=1)
        sessions = hermes_store.Sessions([hermes_store.Entry(tip)], related=[lost])
        sessions.admissions = {
            "lost": (hermes_store.Admission("unknown"),),
            "tip": (hermes_store.Admission(status),),
        }
        adapter = hermes_conversation_store.HermesConversationStore(
            tmp_path,
            persistence=hermes_store.persistence(sessions),
            messages=messages,
            route_cleaner=stubs.UNUSED,
        )
        messages.save(_reply("conv-live", "Latest"))
        original = messages.latest()

        with pytest.raises(conversations.ConversationConflictError):
            await adapter.delete_conversation("conv-live")
        assert messages.latest() == original

    async def test_should_preserve_messages_on_failure_then_delete_sessions_and_routes(
        self,
        tmp_path: pathlib.Path,
        messages: message_store.SqlAlchemyMessageStore,
        cleanups: list[_Cleanup],
    ) -> None:
        tip = hermes_store.Session("tip", chat_id="conv-del", session_key="key")
        parent = hermes_store.Session("parent", session_key="key", started_at=1)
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

        sessions.delete_error = FileNotFoundError("missing session resource")
        with pytest.raises(chat_domain.GatewayUnavailableError):
            await adapter.delete_conversation("conv-del")
        assert messages.latest() == original
        assert cleaned_routes == []

        sessions.delete_error = None
        assert await adapter.delete_conversation("conv-del")
        assert sessions.delete_calls == [
            (("parent", "older", "tip"), True, True, str(tmp_path / "media")),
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
