from __future__ import annotations

from typing import TYPE_CHECKING, Protocol

from apollo_plugin import config as plugin_config

if TYPE_CHECKING:
    from collections.abc import Callable


class NoteHost(Protocol):
    def call_note(self, conversation_id: str, client_message_id: str) -> str | None: ...


class HermesCallNotes:
    def __init__(self, session_env: Callable[[str], str | None]) -> None:
        self._session_env = session_env
        self._host: NoteHost | None = None

    def attach(self, _native: object, host: NoteHost) -> None:
        self._host = host

    def handle_pre_llm_call(self, **payload: object) -> dict[str, str] | None:
        if self._host is None or payload.get("platform") != plugin_config.PLUGIN_NAME:
            return None
        message_id = self._session_env("HERMES_SESSION_MESSAGE_ID")
        conversation_id = self._session_env("HERMES_SESSION_CHAT_ID")
        if message_id is None or conversation_id is None:
            return None
        note = self._host.call_note(conversation_id, message_id)
        return None if note is None else {"context": note}
