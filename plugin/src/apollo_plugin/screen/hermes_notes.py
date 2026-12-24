from __future__ import annotations

from collections.abc import Mapping
from typing import TYPE_CHECKING, Protocol

from apollo_plugin import config as plugin_config
from apollo_plugin.chat import hermes_persistence
from apollo_plugin.screen import notes

if TYPE_CHECKING:
    from collections.abc import Callable


class NoteHost(Protocol):
    def screen_access(self, client_message_id: str) -> notes.Access | None: ...


class ScreenNotes:
    def __init__(self, session_env: Callable[[str], str | None]) -> None:
        self._session_env = session_env
        self._host: NoteHost | None = None

    def attach(self, _native: object, host: NoteHost) -> None:
        self._host = host

    def handle_pre_llm_call(self, **payload: object) -> dict[str, str] | None:
        if self._host is None or payload.get("platform") != plugin_config.PLUGIN_NAME:
            return None
        message_id = self._session_env("HERMES_SESSION_MESSAGE_ID")
        if message_id is None:
            return None
        access = self._host.screen_access(message_id)
        rows = payload.get("conversation_history")
        if access is None or not isinstance(rows, list):
            return None
        note = notes.next_note((_sent_text(row) for row in reversed(rows)), access)
        return None if note is None else {"context": note}


def _sent_text(row: object) -> str:
    if not isinstance(row, Mapping) or row.get("role") != "user":
        return ""
    # Hermes keeps what it added to a message beside the text the user typed.
    sent = row.get("api_content")
    return (
        sent
        if isinstance(sent, str)
        else hermes_persistence.extract_text_content(row.get("content"))
    )
