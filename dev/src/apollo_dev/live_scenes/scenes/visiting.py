from __future__ import annotations

from typing import TYPE_CHECKING

from apollo_dev.device import domain as device_domain
from apollo_dev.live_scenes import domain, lines

if TYPE_CHECKING:
    from apollo_dev.live_scenes import shared_stage, stage

_CHAT = "Fake LLM reply"
_CHAT_BUBBLE = rf"{_CHAT}( #\d+)?"
_NAMELESS = "Apollo"
_CHAT_OFF = "Turn chat off"
_UNSENT = "unsent"
_IN_THE_TEXT_FIELD = 0.93
_BUBBLE_ABOVE_FIELD = 100
_GREETING = "Pick up where you left off"
_REMARK = "It is a lovely day."
_REPLY = "It is, enjoy the sun."


def _ask_in_card(play: shared_stage.SharedStage) -> None:
    play.script_hermes(lines.answers(lines.PARCEL_ANSWER))
    play.open_card()
    play.type_in_card(lines.PARCEL_REQUEST)
    play.see(lines.PARCEL_ANSWER)


def _check_above_text_field(play: stage.Stage) -> None:
    bubble = play.see_closed_bubble(_CHAT_BUBBLE)
    field = play.see("Attach photos or files")
    play.check(
        f"the bubble at {bubble.center} above the text field at {field.center}",
        passed=bubble.center.y < field.center.y - _BUBBLE_ABOVE_FIELD,
    )


@domain.scene(
    "bubble-after-apollo",
    "The bubble stays in Apollo, where it leaves the text field free",
    "A tap on it opens its chat in the card there",
    "It is back in its place after leaving Apollo",
)
def _bubble_after_apollo(play: stage.Stage) -> None:
    _ask_in_card(play)
    play.go_home()
    width, height = play.screen_size()
    play.drag_to(
        play.see_closed_bubble(_CHAT_BUBBLE),
        device_domain.Point(width * 4 // 5, round(height * _IN_THE_TEXT_FIELD)),
    )
    play.pause(2)
    before = play.see_closed_bubble(_CHAT_BUBBLE).center
    play.open_apollo()
    play.see(_GREETING)
    _check_above_text_field(play)
    play.shoot("apollo")
    play.type_unsent("Ask anything", _UNSENT)
    play.pause(2)
    _check_above_text_field(play)
    play.shoot("keyboard")
    play.touch(play.see_closed_bubble(_CHAT_BUBBLE).center)
    play.see(lines.PARCEL_ANSWER)
    play.shoot("card")
    play.go_home()
    after = play.see_closed_bubble(_CHAT_BUBBLE).center
    play.shoot("bubble")
    play.check(f"the bubble at {before} again, at {after}", passed=before == after)
    play.touch(after)
    play.see(lines.PARCEL_ANSWER)


@domain.scene(
    "bubble-after-the-card-led-to-apollo",
    "The bubble stays after Open in Apollo, although nothing was asked",
)
def _from_the_card(play: stage.Stage) -> None:
    play.open_card()
    play.tap("Open in Apollo")
    play.see(_GREETING)
    play.see_closed_bubble(_NAMELESS)
    play.shoot("apollo")
    play.go_home()
    play.see_closed_bubble(_NAMELESS)
    play.shoot("bubble")


@domain.scene(
    "no-bubble-after-the-x",
    "Dropped on the X, the bubble stays away after a visit to Apollo",
    "The next card has no earlier chats beside it",
)
def _after_the_x(play: stage.Stage) -> None:
    _ask_in_card(play)
    play.go_home()
    play.drag_to_the_x(play.see_closed_bubble(_CHAT_BUBBLE))
    play.see_no_closed_bubble(_CHAT_BUBBLE)
    play.open_apollo()
    play.see(_GREETING)
    play.go_home()
    play.see_no_closed_bubble(_CHAT_BUBBLE)
    play.shoot("no-bubble")
    play.open_card()
    play.must_not_see(_CHAT)
    play.shoot("card")


@domain.scene(
    "row-without-the-bubble",
    "Gone with Apollo's process, the bubble leaves its chats in the row",
    "The card still starts with a new chat",
)
def _row_without_the_bubble(play: stage.Stage) -> None:
    _ask_in_card(play)
    play.go_home()
    play.see_closed_bubble(_CHAT_BUBBLE)
    play.kill_apollo()
    play.see_no_closed_bubble(_CHAT_BUBBLE)
    play.open_card()
    play.see(_CHAT)
    play.must_not_see(lines.PARCEL_ANSWER)
    play.shoot("card")
    play.tap(_CHAT)
    play.see(lines.PARCEL_ANSWER)


@domain.scene(
    "x-without-apollo-running",
    "Dropped on the X while Apollo's process is gone, the row is empty too",
)
def _dropped_without_apollo(play: stage.Stage) -> None:
    _ask_in_card(play)
    play.tap("Open in Apollo")
    play.go_home()
    play.see_closed_bubble(_CHAT_BUBBLE)
    play.kill_apollo()
    play.drag_to_the_x(play.see_closed_bubble(_NAMELESS))
    play.see_no_closed_bubble(_NAMELESS)
    play.open_card()
    play.must_not_see(_CHAT)
    play.shoot("card")


@domain.scene(
    "card-in-apollo",
    "Holding the power button in Apollo opens the card over the page there",
    "Back closes it, and the page is as it was",
    "Open in Apollo shows the chat of the card there",
)
def _card_in_apollo(play: stage.Stage) -> None:
    play.script_hermes(lines.answers(lines.PARCEL_ANSWER))
    play.open_apollo()
    play.type_unsent("Ask anything", _UNSENT)
    play.open_card()
    play.must_not_see(_GREETING)
    play.type_in_card(lines.PARCEL_REQUEST)
    play.see(lines.PARCEL_ANSWER)
    play.shoot("card")
    play.go_back()
    play.see(_GREETING)
    play.see(_UNSENT)
    play.must_not_see(lines.PARCEL_ANSWER)
    play.shoot("page")
    play.open_card()
    play.see(lines.PARCEL_ANSWER)
    play.tap("Open in Apollo")
    play.see("Conversations")
    play.see(lines.PARCEL_ANSWER)
    play.shoot("apollo")


@domain.scene(
    "chat-of-a-call-in-apollo",
    "Chat in Apollo opens the card there before Hermes is asked anything",
    "What is said appears there at once and stays when the call ends",
)
def _chat_in_apollo(play: stage.Stage) -> None:
    play.script_voice(
        lines.CUE,
        lines.user_says(_REMARK),
        lines.voice_says(_REPLY),
        *lines.asks(lines.PARCEL_REQUEST),
    )
    play.script_hermes(lines.answers(lines.PARCEL_ANSWER))
    play.start_live()
    play.open_apollo()
    play.see(_GREETING)
    play.tap_beside_bubble("Chat")
    play.see(_CHAT_OFF)
    play.shoot("silent")
    play.cue()
    play.see(_REMARK)
    play.see(_REPLY)
    play.shoot("spoken")
    play.cue()
    play.see(lines.PARCEL_REQUEST)
    play.see(lines.PARCEL_ANSWER)
    play.see(_REMARK)
    play.shoot("answered")
    play.tap("Hang up")
    play.see("Talk live")
    play.see_microphone_free()
    play.see(_REMARK)
    play.see(lines.PARCEL_ANSWER)
    play.shoot("ended")
    play.go_home()
    play.see_closed_bubble(_CHAT_BUBBLE)
    play.shoot("bubble")


@domain.shared_scene(
    "small-talk-in-apollo",
    "A call without a request stays in its chat when it ends in Apollo",
)
def _small_talk(play: shared_stage.SharedStage) -> None:
    play.script_voice(lines.CUE, lines.user_says(_REMARK), lines.voice_says(_REPLY))
    play.start_live()
    play.open_apollo()
    play.see(_GREETING)
    play.tap_beside_bubble("Chat")
    play.cue()
    play.see(_REPLY)
    play.tap("Hang up")
    play.see("Talk live")
    play.see_microphone_free()
    play.see(_REMARK)
    play.see(_REPLY)
    play.must_not_see(_GREETING)
    play.shoot("ended")


CHAPTER = domain.Chapter(
    "Going into Apollo and back",
    (
        _bubble_after_apollo,
        _from_the_card,
        _after_the_x,
        _row_without_the_bubble,
        _dropped_without_apollo,
        _card_in_apollo,
        _chat_in_apollo,
        _small_talk,
    ),
    not_on_mac="On a computer, Pip and his card stay in front of Apollo's window.",
)
