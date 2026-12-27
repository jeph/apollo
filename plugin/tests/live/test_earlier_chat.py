from __future__ import annotations

import pytest

from apollo_plugin.live import earlier_chat

_USER = earlier_chat.Writer.USER
_ASSISTANT = earlier_chat.Writer.ASSISTANT


def _line(text: str) -> earlier_chat.Line:
    return earlier_chat.Line(_USER, text)


_THIRD = "é" * (earlier_chat.MAX_BYTES // 6)


class TestNewestLines:
    def test_should_keep_a_short_chat_whole(self) -> None:
        lines = (_line("Olá 👋"), earlier_chat.Line(_ASSISTANT, "Hi!"))

        assert earlier_chat.newest(lines, is_complete=True) == (
            earlier_chat.EarlierChat(lines)
        )

    def test_should_leave_out_every_line_older_than_the_first_that_is_too_long(
        self,
    ) -> None:
        lines = [_line(text) for text in ("old", "x" * 9_000, _THIRD, "new")]

        assert earlier_chat.newest(lines, is_complete=True) == (
            earlier_chat.EarlierChat(
                (_line(_THIRD), _line("new")),
                is_complete=False,
            )
        )

    @pytest.mark.parametrize("letter", ["a", "é", "日", "🚆"])
    def test_should_cut_off_the_newest_line_when_it_is_too_long_by_itself(
        self, letter: str
    ) -> None:
        lines = [_line("old"), _line(letter * 20_000)]

        chat = earlier_chat.newest(lines, is_complete=True)

        [line] = chat.lines
        size = len(line.text.encode())
        assert line.text.strip(letter) == " […]"
        assert earlier_chat.MAX_BYTES - 4 < size <= earlier_chat.MAX_BYTES
        assert not chat.is_complete

    def test_should_not_hold_more_lines_than_openai_takes(self) -> None:
        lines = [_line(str(number)) for number in range(500)]

        chat = earlier_chat.newest(lines, is_complete=True)

        assert chat == earlier_chat.EarlierChat(
            tuple(lines[-earlier_chat.MAX_LINES :]), is_complete=False
        )
