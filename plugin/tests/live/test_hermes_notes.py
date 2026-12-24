from __future__ import annotations

import pytest

from apollo_plugin.live import call_context, hermes_notes


@pytest.mark.parametrize(
    ("platform", "session", "is_told"),
    [
        ("apollo", {"HERMES_SESSION_MESSAGE_ID": "spoken"}, True),
        ("apollo", {"HERMES_SESSION_MESSAGE_ID": "typed"}, False),
        ("apollo", {}, False),
        ("telegram", {"HERMES_SESSION_MESSAGE_ID": "spoken"}, False),
    ],
    ids=["said in a call", "typed", "without a message", "another platform"],
)
def test_should_tell_hermes_what_was_said_before_a_request(
    platform: str, session: dict[str, str], *, is_told: bool
) -> None:
    notes = call_context.CallNotes()
    notes.remember("spoken", "User: Löschen.\nVoice: The mail from Tom?")
    call_notes = hermes_notes.HermesCallNotes(session.get)
    call_notes.attach(None, notes)

    told = call_notes.handle_pre_llm_call(platform=platform)

    expected = call_context.note("User: Löschen.\nVoice: The mail from Tom?")
    assert told == ({"context": expected} if is_told else None)
