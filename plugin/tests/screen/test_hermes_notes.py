from __future__ import annotations

from typing import TYPE_CHECKING

import pytest

from apollo_plugin.screen import hermes_notes, notes

if TYPE_CHECKING:
    from collections.abc import Mapping

_FROM_ASSISTANT = {"role": "user", "content": "What is this?"}
_NOW_AVAILABLE = {
    "role": "user",
    "content": "What is this?",
    "api_content": f"What is this?\n\n{notes.AVAILABLE}",
}
_LEFT = {
    "role": "user",
    "content": "Thanks",
    "api_content": f"Thanks\n\n{notes.UNAVAILABLE}",
}
_REPLY = {"role": "assistant", "content": "A tram."}


def _note(
    history: list[object],
    *,
    can_show_screen: bool,
    platform: str = "apollo",
    session: Mapping[str, str] | None = None,
) -> dict[str, str] | None:
    offers = notes.ScreenOffers()
    offers.remember("message-1", can_show_screen=can_show_screen)
    if session is None:
        session = {"HERMES_SESSION_MESSAGE_ID": "message-1"}
    screen_notes = hermes_notes.ScreenNotes(session.get)
    screen_notes.attach(None, offers)
    return screen_notes.handle_pre_llm_call(
        platform=platform, conversation_history=history
    )


class TestScreenNotes:
    @pytest.mark.parametrize(
        "history",
        [
            pytest.param([_FROM_ASSISTANT], id="new chat"),
            pytest.param([_NOW_AVAILABLE, _REPLY, _LEFT], id="back after leaving"),
        ],
    )
    def test_should_announce_the_tool_when_the_user_starts_asking_from_the_assistant(
        self, history: list[object]
    ) -> None:
        assert _note(history, can_show_screen=True) == {"context": notes.AVAILABLE}

    def test_should_say_the_user_left_on_their_first_message_from_elsewhere(
        self,
    ) -> None:
        history: list[object] = [_NOW_AVAILABLE, _REPLY, _FROM_ASSISTANT]

        assert _note(history, can_show_screen=False) == {"context": notes.UNAVAILABLE}

    @pytest.mark.parametrize(
        ("history", "can_show_screen"),
        [
            pytest.param([_FROM_ASSISTANT], False, id="never in the assistant"),
            pytest.param([_NOW_AVAILABLE, _REPLY], True, id="still in the assistant"),
            pytest.param([_NOW_AVAILABLE, _LEFT, _REPLY], False, id="still elsewhere"),
        ],
    )
    def test_should_stay_silent_while_nothing_changes(
        self, history: list[object], *, can_show_screen: bool
    ) -> None:
        assert _note(history, can_show_screen=can_show_screen) is None

    def test_should_find_the_note_in_a_message_with_a_picture(self) -> None:
        with_picture = {
            "role": "user",
            "content": [
                {"type": "text", "text": "What is this?"},
                {"type": "image_url", "image_url": {"url": "data:image/png;base64,"}},
                {"type": "text", "text": notes.AVAILABLE},
            ],
        }

        assert _note([with_picture, _REPLY], can_show_screen=True) is None

    def test_should_ignore_a_note_that_hermes_only_quotes(self) -> None:
        quoted = {"role": "assistant", "content": notes.AVAILABLE}

        assert _note([quoted], can_show_screen=False) is None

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
        note = _note([], can_show_screen=True, platform=platform, session=session)

        assert note is None


class TestScreenOffers:
    def test_should_forget_the_oldest_messages(self) -> None:
        offers = notes.ScreenOffers()

        for number in range(300):
            offers.remember(f"message-{number}", can_show_screen=True)

        assert offers.can_show_screen("message-0") is None
        assert offers.can_show_screen("message-299") is True
