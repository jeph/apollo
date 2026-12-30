from __future__ import annotations

from apollo_plugin.chat import attachments

_MAX_ATTACHMENT_MB = attachments.MAX_BYTES // (1024 * 1024)

PLATFORM_HINT = (
    "You are replying in the Apollo app on the user's mobile device or computer. "
    "Your terminal, files and browser are on the machine Hermes runs on, which is "
    "usually not the device the user is holding. Do not assume that files, apps or "
    "sign-ins on one exist on the other. "
    "Replies render as GitHub-flavored Markdown. "
    "Apollo cannot open file paths or file:// links, so never link to a local file. "
    "To share a file, put MEDIA:/absolute/path/to/file on its own line; it arrives "
    "as an attachment the user can open or save "
    f"(up to {_MAX_ATTACHMENT_MB} MB per file). "
    "Attach only files the user asked for or needs to see. "
    "When you only mention a file, write its path as inline code."
)
