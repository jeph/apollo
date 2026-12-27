from __future__ import annotations

from typing import TYPE_CHECKING

from apollo_plugin.live import earlier_chat

if TYPE_CHECKING:
    from collections.abc import Mapping

_CONTENT_TYPES = {
    earlier_chat.Writer.USER: "input_text",
    earlier_chat.Writer.ASSISTANT: "output_text",
}

_INTRODUCTION = """\
# The chat before this call
The messages after this are from the user's chat with Hermes before this call, oldest \
first. They are only background and may be out of date. Use them to understand the \
user and to answer questions about them.
"""
_LEFT_OUT = """\
Only the latest part of the chat is here. Older messages are left out. If the user \
means something that isn't here, never guess and never say that it didn't happen: hand \
it to Hermes, who has the whole chat.
"""

# Without this at the end, the voice answers a question that Hermes is working on.
_END = """\
That was the chat before this call. Hermes takes care of anything still open in it, so \
don't answer it, continue it or bring it up by yourself. The call starts now. Say \
nothing until the user speaks to you or Hermes has something new.
"""


def message(
    role: str, text: str, content_type: str = "input_text"
) -> dict[str, object]:
    return {
        "type": "message",
        "role": role,
        "content": [{"type": content_type, "text": text}],
    }


def as_messages(chat: earlier_chat.EarlierChat) -> list[Mapping[str, object]]:
    if not chat.lines:
        return []
    introduction = _INTRODUCTION if chat.is_complete else _INTRODUCTION + _LEFT_OUT
    return [
        message("developer", introduction),
        *(
            message(line.writer, line.text, _CONTENT_TYPES[line.writer])
            for line in chat.lines
        ),
        message("developer", _END),
    ]
