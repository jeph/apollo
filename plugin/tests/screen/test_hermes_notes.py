from __future__ import annotations

from typing import TYPE_CHECKING

import pytest

from apollo_plugin.screen import hermes_notes, notes

if TYPE_CHECKING:
    from collections.abc import Mapping

_SCREEN_NOTE = (
    "[Apollo: The user is now asking from the phone assistant, so look_at_screen is "
    "available. If seeing their screen would help, call it first, before other work, "
    "because they may switch apps or close the assistant at any time. It can still "
    "fail.]"
)
_LEFT_NOTE = (
    "[Apollo: The user has left the phone assistant, so look_at_screen is not expected "
    "to work anymore.]"
)
_CONTROL_NOTE = notes.CONTROL_AVAILABLE
_CONTROL_OFF_NOTE = notes.CONTROL_OFF
_CONTROL_LEFT_NOTE = notes.CONTROL_LEFT
_PLAIN = {"role": "user", "content": "What is this?"}
_REPLY = {"role": "assistant", "content": "A tram."}


def _noted(note: str) -> dict[str, object]:
    return {
        "role": "user",
        "content": "What is this?",
        "api_content": f"What is this?\n\n{note}",
    }


def _note(
    history: list[object],
    access: notes.Access,
    *,
    platform: str = "apollo",
    session: Mapping[str, str] | None = None,
) -> dict[str, str] | None:
    offers = notes.ScreenOffers()
    offers.remember("message-1", access)
    if session is None:
        session = {"HERMES_SESSION_MESSAGE_ID": "message-1"}
    screen_notes = hermes_notes.ScreenNotes(session.get)
    screen_notes.attach(None, offers)
    return screen_notes.handle_pre_llm_call(
        platform=platform, conversation_history=history
    )


class TestScreenNotes:
    @pytest.mark.parametrize(
        ("history", "access", "note"),
        [
            pytest.param(
                [_PLAIN], notes.Access.SCREEN, _SCREEN_NOTE, id="nothing to screen"
            ),
            pytest.param(
                [_PLAIN], notes.Access.CONTROL, _CONTROL_NOTE, id="nothing to control"
            ),
            pytest.param(
                [_noted(_SCREEN_NOTE), _REPLY, _PLAIN],
                notes.Access.NONE,
                _LEFT_NOTE,
                id="screen to nothing",
            ),
            pytest.param(
                [_noted(_SCREEN_NOTE), _REPLY],
                notes.Access.CONTROL,
                _CONTROL_NOTE,
                id="screen to control",
            ),
            pytest.param(
                [_noted(_CONTROL_NOTE), _REPLY],
                notes.Access.SCREEN,
                _CONTROL_OFF_NOTE,
                id="control to screen",
            ),
            pytest.param(
                [_noted(_CONTROL_NOTE), _REPLY, _PLAIN],
                notes.Access.NONE,
                _CONTROL_LEFT_NOTE,
                id="control to nothing",
            ),
            pytest.param(
                [_noted(_CONTROL_NOTE), _noted(_CONTROL_LEFT_NOTE)],
                notes.Access.CONTROL,
                _CONTROL_NOTE,
                id="back with control",
            ),
            pytest.param(
                [_noted(_CONTROL_NOTE), _noted(_CONTROL_LEFT_NOTE)],
                notes.Access.SCREEN,
                _SCREEN_NOTE,
                id="back without control",
            ),
        ],
    )
    def test_should_tell_hermes_when_the_access_changes(
        self, history: list[object], access: notes.Access, note: str
    ) -> None:
        assert _note(history, access) == {"context": note}

    @pytest.mark.parametrize(
        ("history", "access"),
        [
            pytest.param([_PLAIN], notes.Access.NONE, id="never in the assistant"),
            pytest.param(
                [_noted(_SCREEN_NOTE), _REPLY], notes.Access.SCREEN, id="still screen"
            ),
            pytest.param(
                [_noted(_CONTROL_NOTE), _REPLY, _PLAIN],
                notes.Access.CONTROL,
                id="still control",
            ),
            pytest.param(
                [_noted(_CONTROL_NOTE), _noted(_CONTROL_OFF_NOTE), _REPLY],
                notes.Access.SCREEN,
                id="control still off",
            ),
            pytest.param(
                [_noted(_SCREEN_NOTE), _noted(_LEFT_NOTE), _REPLY],
                notes.Access.NONE,
                id="still elsewhere",
            ),
            pytest.param(
                [_noted(_CONTROL_NOTE), _noted(_CONTROL_LEFT_NOTE), _REPLY],
                notes.Access.NONE,
                id="still elsewhere after control",
            ),
        ],
    )
    def test_should_stay_silent_while_nothing_changes(
        self, history: list[object], access: notes.Access
    ) -> None:
        assert _note(history, access) is None

    def test_should_go_by_the_last_note_in_a_message(self) -> None:
        merged = _noted(f"{_CONTROL_NOTE}\n\nThanks\n\n{_CONTROL_OFF_NOTE}")

        assert _note([merged], notes.Access.SCREEN) is None

    def test_should_find_the_note_in_a_message_with_a_picture(self) -> None:
        with_picture = {
            "role": "user",
            "content": [
                {"type": "text", "text": "What is this?"},
                {"type": "image_url", "image_url": {"url": "data:image/png;base64,"}},
                {"type": "text", "text": _SCREEN_NOTE},
            ],
        }

        assert _note([with_picture, _REPLY], notes.Access.SCREEN) is None

    def test_should_ignore_a_note_that_hermes_only_quotes(self) -> None:
        quoted = {"role": "assistant", "content": _CONTROL_NOTE}

        assert _note([quoted], notes.Access.NONE) is None

    def test_should_name_every_phone_tool_when_control_starts(self) -> None:
        for name in (
            "look_at_screen",
            "phone_open_app",
            "phone_tap",
            "phone_type",
            "phone_scroll",
            "phone_swipe",
            "phone_press_key",
            "phone_perform_action",
        ):
            assert name in _CONTROL_NOTE

    @pytest.mark.parametrize(
        ("platform", "session"),
        [
            pytest.param("subagent", None, id="a subagent"),
            pytest.param("apollo", {}, id="a turn Hermes started"),
            pytest.param(
                "apollo",
                {"HERMES_SESSION_MESSAGE_ID": "before-a-restart"},
                id="a message from an earlier run",
            ),
        ],
    )
    def test_should_stay_silent_when_the_source_is_unknown(
        self, platform: str, session: dict[str, str] | None
    ) -> None:
        note = _note([], notes.Access.CONTROL, platform=platform, session=session)

        assert note is None


class TestScreenOffers:
    def test_should_forget_the_oldest_messages(self) -> None:
        offers = notes.ScreenOffers()

        for number in range(300):
            offers.remember(f"message-{number}", notes.Access.CONTROL)

        assert offers.screen_access("message-0") is None
        assert offers.screen_access("message-299") is notes.Access.CONTROL
