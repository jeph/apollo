from __future__ import annotations

import pytest

from apollo_plugin.chat import hermes_emoji


class TestConversationEmoji:
    @pytest.mark.parametrize(
        ("reply", "expected"),
        [(" 👩🏽‍💻\n", "👩🏽‍💻"), ("🇯🇵", "🇯🇵"), ("🌤", "🌤️"), ("1️⃣", "1️⃣")],
    )
    def test_should_accept_a_single_complete_emoji(
        self, reply: str, expected: str
    ) -> None:
        assert hermes_emoji.single_emoji(reply) == expected

    @pytest.mark.parametrize("reply", ["", "B", "1", "🏽", "🐛🐛", "Try 🐛", ":bug:"])
    def test_should_discard_invalid_model_output(self, reply: str) -> None:
        assert hermes_emoji.single_emoji(reply) is None
