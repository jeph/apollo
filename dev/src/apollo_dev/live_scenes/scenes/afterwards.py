from __future__ import annotations

from typing import TYPE_CHECKING

from apollo_dev.live_scenes import domain, lines

if TYPE_CHECKING:
    from apollo_dev.live_scenes import shared_stage

_VOICE = "Cove"


@domain.shared_scene(
    "chat-afterwards",
    "The chat has the request and the result",
    "A told result is not unread",
)
def _read_chat(play: shared_stage.SharedStage) -> None:
    play.script_voice(*lines.asks(lines.PARCEL_REQUEST))
    play.start_live()
    answer = lines.parcel_for(play.call().id)
    play.script_hermes(lines.answers(answer))
    play.cue()
    play.hear(answer)
    play.see_bubble("listening")
    play.pause(3)
    play.drag_bubble_to_the_x()
    play.see_no_bubble()
    play.check("that a told result is read", passed=play.new_unread_chats() == 0)
    play.open_newest_chat()
    play.see(lines.PARCEL_REQUEST)
    play.see(answer)
    play.shoot("chat")


@domain.shared_scene(
    "chat-unread",
    "A result that was not told is unread in the list of chats",
    "Opening the chat makes it read",
)
def _unread_chat(play: shared_stage.SharedStage) -> None:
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


@domain.shared_scene("chat-goes-on", "Live started from a chat goes on in that chat")
def _next_call(play: shared_stage.SharedStage) -> None:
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


@domain.shared_scene(
    "settings", "Open in Live and the voice chosen in the settings count at once"
)
def _settings(play: shared_stage.SharedStage) -> None:
    play.open_apollo()
    for label in ("Conversations", "Settings", "Assistant", "Live"):
        play.tap(label)
    play.tap("Open in Live")
    play.shoot("settings")
    play.tap("Choose, Voice")
    play.tap(_VOICE)
    play.shoot("voice")
    play.go_home()
    play.call_assistant()
    play.see_bubble("listening")
    play.shoot("listening")
    used = str(play.call().session)
    play.check(f"the chosen voice in the call: {used}", passed=_VOICE.lower() in used)


CHAPTER = domain.Chapter(
    "The chat and the settings", (_read_chat, _unread_chat, _next_call, _settings)
)
