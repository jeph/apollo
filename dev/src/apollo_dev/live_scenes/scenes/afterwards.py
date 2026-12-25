from __future__ import annotations

from typing import TYPE_CHECKING

from apollo_dev.live_scenes import domain, lines

if TYPE_CHECKING:
    from apollo_dev.live_scenes import stage

_VOICE = "Cove"


def _read_chat(play: stage.Stage) -> None:
    small_talk = "It is going very well today, thank you for asking me that."
    play.script_voice(
        lines.CUE,
        lines.user_says("How is it going?"),
        lines.voice_says(small_talk),
        *lines.asks(lines.PARCEL_REQUEST),
    )
    play.script_hermes(lines.answers(lines.PARCEL_ANSWER))
    play.start_live()
    play.cue()
    play.hear(small_talk)
    play.cue()
    play.hear(lines.PARCEL_ANSWER)
    play.see_bubble("listening")
    play.pause(3)
    play.drag_bubble_to_the_x()
    play.see_no_bubble()
    play.check("that a told result is read", passed=play.new_unread_chats() == 0)
    play.open_newest_chat()
    play.see(lines.PARCEL_REQUEST)
    play.see(lines.PARCEL_ANSWER)
    play.must_not_see(small_talk)
    play.shoot("chat")


def _unread_chat(play: stage.Stage) -> None:
    play.script_voice(*lines.asks(lines.PARCEL_REQUEST))
    play.script_hermes(lines.works(20), lines.answers(lines.PARCEL_ANSWER))
    play.start_live()
    play.cue()
    play.wait_for_hermes_request(lines.PARCEL_REQUEST)
    play.drag_bubble_to_the_x()
    play.see_no_bubble()
    play.wait_until(
        "the result as unread in the chat", lambda: play.new_unread_chats() == 1
    )
    play.open_apollo()
    play.tap("Conversations")
    play.see("Unread")
    play.shoot("chats")
    play.tap("Unread")
    play.see(lines.PARCEL_ANSWER)
    play.shoot("chat")
    play.wait_until("that the chat is read", lambda: play.new_unread_chats() == 0)


def _next_call(play: stage.Stage) -> None:
    play.script_voice(*lines.asks(lines.PARCEL_REQUEST))
    play.script_hermes(lines.answers(lines.PARCEL_ANSWER))
    play.start_live()
    play.cue()
    play.hear(lines.PARCEL_ANSWER)
    play.drag_bubble_to_the_x()
    play.see_no_bubble()
    play.open_newest_chat_in_card()
    play.see(lines.PARCEL_REQUEST)
    play.see(lines.PARCEL_ANSWER)
    play.script_voice(*lines.asks("And when does it close?"))
    play.script_hermes(lines.answers("It closes at seven."))
    play.tap("Talk live")
    play.see_bubble("listening")
    play.cue()
    play.hear("It closes at seven.")
    play.check(
        "both requests in one chat",
        passed=play.hermes_was_asked(lines.PARCEL_REQUEST, "And when does it close?"),
    )
    play.shoot("told")


def _settings(play: stage.Stage) -> None:
    play.open_apollo()
    for label in ("Conversations", "Settings", "Assistant", "Live"):
        play.tap(label)
    play.tap("Open in Live")
    play.shoot("settings")
    play.tap("Choose, Voice")
    play.tap(_VOICE)
    play.shoot("voice")
    play.go_home()
    play.hold_power()
    play.see_bubble("listening")
    play.shoot("listening")
    used = str(play.call().session)
    play.check(f"the chosen voice in the call: {used}", passed=_VOICE.lower() in used)


CHAPTER = domain.Chapter(
    "The chat and the settings",
    (
        domain.Scene(
            "chat-afterwards",
            (
                "The chat has the request and the result, but no small talk",
                "A told result is not unread",
            ),
            _read_chat,
        ),
        domain.Scene(
            "chat-unread",
            (
                "A result that was not told is unread in the list of chats",
                "Opening the chat makes it read",
            ),
            _unread_chat,
        ),
        domain.Scene(
            "chat-goes-on",
            ("Live started from a chat goes on in that chat",),
            _next_call,
        ),
        domain.Scene(
            "settings",
            ("Open in Live and the voice chosen in the settings count at once",),
            _settings,
        ),
    ),
)
