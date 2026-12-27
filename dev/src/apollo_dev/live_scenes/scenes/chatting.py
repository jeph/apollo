from __future__ import annotations

from typing import TYPE_CHECKING

from apollo_dev.device import domain as device_domain
from apollo_dev.live_scenes import domain, lines

if TYPE_CHECKING:
    from apollo_dev.live_scenes import stage

_GREETING = "Hello there, how are you?"
_REPLY = "Doing well. What can I do for you?"
_TYPED = "Make it 5 people, under Conceicao."
_ANSWER = "Canto da Vila has a table for five at a quarter past eight."
_LONG_QUESTION = (
    "Grüße! 👩‍👩‍👧‍👦 " + "Can you tell me more about 京都 and café Müller? " * 6
).strip()
_LONG_TYPED = f"{'Please check this too, ' * 12}and the last thing on the list."
_END_OF_LONG_ANSWER = "That is all. 🎉"
_LONG_ANSWER = (
    f"{'The table near the window is still free. ' * 20}{_END_OF_LONG_ANSWER}"
)
_CHAT_OFF = "Turn chat off"
_BUBBLE_IN_CARD = "Live call"
_SETTINGS = "The settings of the phone."
_COVERED_SECONDS = 8
_QUIET_SECONDS = 100
_ENDED = "Live hung up after 2 quiet minutes"


def _open_chat(play: stage.Stage) -> None:
    play.tap_beside_bubble("Chat")
    play.see(_CHAT_OFF)


@domain.scene(
    "chat-in-live",
    "Chat is the button closest to the bubble and opens the card",
    "What both say appears there as they say it",
    "A tap on the bubble folds the card and opens it again, and the call goes on",
    "Chat off brings the buttons beside the bubble back",
)
def _in_live(play: stage.Stage) -> None:
    play.script_voice(
        lines.CUE, lines.user_says(_GREETING), lines.voice_says(_REPLY), lines.CUE
    )
    play.start_live()
    play.tap_bubble()
    play.see("Chat")
    play.shoot("buttons")
    play.tap("Chat")
    play.see(_CHAT_OFF)
    play.shoot("card")
    play.cue()
    play.see(_GREETING)
    play.see(_REPLY)
    play.shoot("spoken")
    play.tap(_BUBBLE_IN_CARD)
    play.see_bubble("listening")
    play.shoot("folded")
    play.tap_bubble()
    play.see(_CHAT_OFF)
    play.see(_REPLY)
    play.tap(_CHAT_OFF)
    play.see_bubble("listening")
    play.tap_bubble()
    play.see("Hang up")
    play.shoot("chat-off")
    play.see_call("active")


@domain.scene(
    "chat-typed-while-muted",
    "A typed message starts the chat of the call and reaches Hermes",
    "The voice knows it, and reads the answer to a muted user",
    "The bubble keeps its color",
)
def _typed_while_muted(play: stage.Stage) -> None:
    play.script_hermes(lines.works(8), lines.answers(_ANSWER))
    play.start_live()
    _open_chat(play)
    play.tap("Mute")
    play.see("Unmute")
    play.shoot("muted")
    play.type_in_card(_TYPED)
    play.wait_for_note(_TYPED)
    play.shoot("typed")
    play.hear(_ANSWER)
    play.see(_ANSWER)
    play.shoot("answered")
    play.check("the answer only once", passed=play.heard(_ANSWER) == 1)
    play.check("that the user is still muted", passed=play.sees("Unmute"))


@domain.scene(
    "chat-typed-and-spoken",
    "A typed message adds to what Hermes is doing",
    "One answer covers both and is read once",
)
def _typed_and_spoken(play: stage.Stage) -> None:
    play.script_voice(*lines.asks(lines.PARCEL_REQUEST))
    play.script_hermes(lines.works(25), lines.answers(lines.PARCEL_ANSWER))
    play.start_live()
    _open_chat(play)
    play.cue()
    play.wait_for_hermes_request(lines.PARCEL_REQUEST)
    play.type_in_card(_TYPED)
    play.hear(lines.PARCEL_ANSWER)
    play.check(
        "the typed message in the work in progress",
        passed=play.hermes_was_asked(lines.PARCEL_REQUEST, _TYPED),
    )
    play.pause(5)
    play.check("one answer", passed=play.heard(lines.PARCEL_ANSWER) == 1)
    play.shoot("answered")


@domain.scene(
    "chat-long-texts",
    "Long texts, emoji and other scripts fit the card, spoken and typed",
    "The newest text is in view",
)
def _long_texts(play: stage.Stage) -> None:
    play.script_voice(
        lines.CUE,
        lines.user_says(_LONG_QUESTION),
        lines.voice_says("Sí, claro. 😀 どうぞ。"),
    )
    play.script_hermes(lines.answers(_LONG_ANSWER))
    play.start_live()
    _open_chat(play)
    play.cue()
    play.see("Sí, claro. 😀 どうぞ。")
    play.shoot("spoken")
    play.type_in_card(_LONG_TYPED)
    play.wait_for_note("the last thing on the list")
    play.see(_END_OF_LONG_ANSWER)
    play.shoot("answered")


@domain.scene(
    "chat-left-side", "The bubble stays at the left when it was there, with its buttons"
)
def _at_the_left(play: stage.Stage) -> None:
    play.start_live()
    width, height = play.screen_size()
    play.drag_bubble(device_domain.Point(width // 5, height // 2))
    play.pause(2)
    _open_chat(play)
    center = play.see(_BUBBLE_IN_CARD).center
    play.check(f"the bubble at the left, not at {center}", passed=center.x < width / 4)
    play.shoot("card")


@domain.scene(
    "chat-hang-up",
    "Hang up in the card ends the call, and the card goes on without it",
)
def _hanging_up(play: stage.Stage) -> None:
    play.start_live()
    _open_chat(play)
    play.tap("Hang up")
    play.see("Talk live")
    play.see_microphone_free()
    play.shoot("over")


@domain.scene(
    "chat-power-button", "Holding the power button ends the call and keeps the card"
)
def _with_the_power_button(play: stage.Stage) -> None:
    play.start_live()
    _open_chat(play)
    play.type_in_card(_TYPED)
    play.hold_power()
    play.see("Talk live")
    play.see(_TYPED)
    play.see_microphone_free()
    play.shoot("over")


@domain.scene(
    "chat-share-screen",
    "Share screen folds the card before Android asks",
    "The voice gets no picture while the card covers the screen, but one afterwards",
)
def _sharing(play: stage.Stage) -> None:
    play.show_note("The home screen.")
    play.start_live()
    _open_chat(play)
    play.tap("Share screen")
    play.accept_sharing()
    play.see_bubble("sees your screen")
    play.wait_for_note("The home screen.")
    play.show_note(_SETTINGS)
    play.tap_bubble()
    play.see("Stop sharing")
    play.shoot("sharing")
    play.open_settings()
    play.pause(_COVERED_SECONDS)
    play.check("no picture under the card", passed=not play.voice_knows(_SETTINGS))
    play.tap(_BUBBLE_IN_CARD)
    play.wait_for_note(_SETTINGS)


@domain.scene(
    "chat-share-by-voice",
    "The card folds when the voice needs to see the screen, so that Android can ask",
)
def _shared_by_voice(play: stage.Stage) -> None:
    play.script_voice(
        lines.CUE,
        lines.user_says("What is on my screen?"),
        lines.voice_says("Can you show me?"),
    )
    play.start_live()
    _open_chat(play)
    play.cue()
    play.accept_sharing()
    play.see_bubble("sees your screen")
    play.shoot("sharing")


@domain.scene(
    "chat-quiet",
    "Tapping in the card keeps a quiet call going",
    "After two quiet minutes, the card says that the call ended",
)
def _when_quiet(play: stage.Stage) -> None:
    play.start_live()
    _open_chat(play)
    play.pause(_QUIET_SECONDS)
    play.tap("Mute")
    play.pause(_QUIET_SECONDS)
    play.see_call("active")
    play.see(_ENDED)
    play.shoot("over")


CHAPTER = domain.Chapter(
    "Chat in Live",
    (
        _in_live,
        _typed_while_muted,
        _typed_and_spoken,
        _long_texts,
        _at_the_left,
        _sharing,
        _shared_by_voice,
        _hanging_up,
        _with_the_power_button,
        _when_quiet,
    ),
)
