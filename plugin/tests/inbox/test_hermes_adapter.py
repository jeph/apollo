from __future__ import annotations

import asyncio
import sys
import types

import pytest

from apollo_plugin.inbox import domain, hermes_adapter


class TestStandaloneInboxSender:
    def test_should_persist_text_verbatim_and_return_the_card_id(self) -> None:
        saved: list[str] = []

        def save(message: str) -> domain.InboxCard:
            saved.append(message)
            return domain.InboxCard(
                card_id=42,
                title=None,
                content=message,
                created_at_ms=100,
            )

        sender = hermes_adapter.StandaloneInboxSender(save)
        result = asyncio.run(
            sender(
                object(),
                "inbox",
                "  今日\n**News**\n",
                thread_id=None,
                media_files=[],
                force_document=False,
            ),
        )

        assert result == {"success": True, "message_id": "42"}
        assert saved == ["  今日\n**News**\n"]

    @pytest.mark.parametrize(
        ("chat_id", "thread_id", "message", "media_files"),
        [
            ("other", None, "hello", None),
            ("inbox", "topic", "hello", None),
            ("inbox", None, " \t\n", None),
            ("inbox", None, "caption", [("report.pdf", False)]),
        ],
    )
    def test_should_reject_unsupported_sends_without_saving(
        self,
        chat_id: str,
        thread_id: str | None,
        message: str,
        media_files: list[tuple[str, bool]] | None,
    ) -> None:
        def unexpected_save(_message: str) -> domain.InboxCard:
            pytest.fail("Unexpected inbox write")

        sender = hermes_adapter.StandaloneInboxSender(unexpected_save)
        result = asyncio.run(
            sender(
                object(),
                chat_id,
                message,
                thread_id=thread_id,
                media_files=media_files,
            ),
        )

        assert result["error"]
        assert "success" not in result

    @pytest.mark.parametrize(
        "error",
        [OSError("private"), domain.InboxUnavailableError("private")],
    )
    def test_should_report_write_failures_without_exposing_storage_details(
        self,
        error: Exception,
    ) -> None:
        def fail_save(_message: str) -> domain.InboxCard:
            raise error

        sender = hermes_adapter.StandaloneInboxSender(fail_save)

        result = asyncio.run(sender(object(), "inbox", "hello"))

        assert result == {"error": "Could not save the Apollo inbox message"}


class TestReplyHistory:
    def test_should_remove_only_the_matching_hermes_quote_from_the_start(
        self,
        monkeypatch: pytest.MonkeyPatch,
    ) -> None:
        module = types.ModuleType("gateway.inbound_reply_context")
        monkeypatch.setattr(
            module,
            "reply_pointer",
            lambda text: f'[Replying to: "{text}"]',
            raising=False,
        )
        monkeypatch.setitem(sys.modules, "gateway.inbound_reply_context", module)
        card = domain.InboxCard(
            card_id=1,
            title="Backup",
            content="Failed",
            created_at_ms=1,
            raw_content="Report\nFailed",
        )
        reply = 'Why?\n\n[Replying to: "Report\nFailed"]'
        quoted = f'[Replying to: "Report\nFailed"]\n\n{reply}'
        other = f'[Replying to: "Another message"]\n\n{reply}'

        assert hermes_adapter.without_card_quote(quoted, card) == reply
        assert hermes_adapter.without_card_quote(other, card) == other


class TestCronTitle:
    @pytest.mark.parametrize(
        ("metadata", "expected"),
        [
            ({"job_id": "a1", "notify": True}, "Daily news"),
            ({"job_id": "deleted"}, None),
            ({"job_id": "unnamed"}, None),
            ({"job_id": 123}, None),
            (None, None),
        ],
    )
    def test_should_use_the_scheduled_job_name_when_available(
        self,
        monkeypatch: pytest.MonkeyPatch,
        metadata: dict[str, object] | None,
        expected: str | None,
    ) -> None:
        jobs = {"a1": {"name": "Daily news"}, "unnamed": {"name": "  "}}
        module = types.ModuleType("cron.jobs")
        monkeypatch.setattr(module, "get_job", jobs.get, raising=False)
        monkeypatch.setitem(sys.modules, "cron.jobs", module)

        assert hermes_adapter.cron_title(metadata) == expected


_WRAPPED = (
    "Cronjob Response: Daily news\n"
    "(job_id: a1)\n"
    "-------------\n\n"
    "  今日\n\n-------------\n\nMore news\n"
    "\n\nTo stop or manage this job, send me a new message "
    '(e.g. "stop reminder Daily news").'
)


class TestUnwrapCronResponse:
    def test_should_preserve_body_whitespace_and_internal_separators(self) -> None:
        result = hermes_adapter.unwrap_cron_response(_WRAPPED, {"job_id": "a1"})

        assert result == "  今日\n\n-------------\n\nMore news\n"

    @pytest.mark.parametrize(
        ("content", "metadata"),
        [
            (_WRAPPED, None),
            (_WRAPPED, {"job_id": "other"}),
            (
                _WRAPPED.replace("stop reminder Daily", "stop reminder Evening"),
                {"job_id": "a1"},
            ),
            (_WRAPPED + "\nMore", {"job_id": "a1"}),
            ("Raw output", {"job_id": "a1"}),
        ],
    )
    def test_should_leave_other_messages_intact(
        self,
        content: str,
        metadata: dict[str, object] | None,
    ) -> None:
        assert hermes_adapter.unwrap_cron_response(content, metadata) == content
