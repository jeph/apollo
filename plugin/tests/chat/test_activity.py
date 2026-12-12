from __future__ import annotations

from apollo_plugin.chat import activity


class TestActivityTextAndPayloads:
    def test_should_truncate_overlong_utf8_text_on_character_boundaries(self) -> None:
        raw = "🍝" * 10

        truncated = activity.truncate_utf8_text(raw, max_bytes=16)

        assert truncated == "🍝🍝🍝…"
        assert len(truncated.encode("utf-8")) <= 16

    def test_should_leave_short_text_unchanged(self) -> None:
        raw = "Searching the web for pasta near home"

        assert activity.truncate_utf8_text(raw, max_bytes=64) == raw

    def test_should_serialize_tool_payloads_deterministically_with_unicode(
        self,
    ) -> None:
        assert activity.serialize_tool_payload(None) is None
        assert activity.serialize_tool_payload("raw output\nline 2") == (
            "raw output\nline 2"
        )
        assert (
            activity.serialize_tool_payload(
                {"query": "pasta 🍝", "count": 3},
            )
            == '{"count": 3, "query": "pasta 🍝"}'
        )
        assert activity.serialize_tool_payload(["a", "b"]) == '["a", "b"]'
