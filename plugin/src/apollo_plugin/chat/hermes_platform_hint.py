from __future__ import annotations

from apollo_plugin.chat import attachments
from apollo_plugin.screen import tool_result

_MAX_ATTACHMENT_MB = attachments.MAX_BYTES // (1024 * 1024)

PLATFORM_HINT = (
    "You are replying in the Apollo app on the user's phone or computer. "
    "Replies render as GitHub-flavored Markdown. "
    "Apollo cannot open file paths or file:// links, so never link to a local file. "
    "To share a file, put MEDIA:/absolute/path/to/file on its own line; it arrives "
    "as an attachment the user can open or save "
    f"(up to {_MAX_ATTACHMENT_MB} MB per file). "
    "Attach only files the user asked for or needs to see. "
    "When you only mention a file, write its path as inline code. "
    "When the user asks about something on their screen that the chat does not "
    f'explain, such as "what is this?", call {tool_result.TOOL_NAME} (no arguments) '
    "without asking permission first. It also works after they close Apollo's "
    "assistant to show you another app, as long as its bubble stays on screen."
)
