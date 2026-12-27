from __future__ import annotations

import pytest

from apollo_plugin.live import chatgpt_messages, earlier_chat


class TestMessagesForTheVoice:
    def test_should_send_nothing_without_an_earlier_chat(self) -> None:
        assert chatgpt_messages.as_messages(earlier_chat.EarlierChat()) == []

    @pytest.mark.parametrize("is_complete", [True, False])
    def test_should_only_say_that_messages_are_left_out_when_they_are(
        self, *, is_complete: bool
    ) -> None:
        chat = earlier_chat.EarlierChat(
            (earlier_chat.Line(earlier_chat.Writer.USER, "Hi"),),
            is_complete=is_complete,
        )

        introduction = str(chatgpt_messages.as_messages(chat)[0])

        assert ("left out" in introduction) is not is_complete
