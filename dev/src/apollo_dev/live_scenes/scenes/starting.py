from __future__ import annotations

import time

from apollo_dev.device import domain as device_domain
from apollo_dev.live_scenes import (
    app_preferences,
    domain,
    lines,
    shared_stage,
    stage,
)

_CHAT_BUBBLE = r"Fake LLM reply( #\d+)?"
_SAME_HEIGHT_PIXELS = 10
_SLOW_ANSWER_SECONDS = 20
_TWO_HOURS = 2 * 60 * 60


@domain.scene(
    "start-button",
    "The top of the card has the Live button, and a tap closes the card",
    "The bubble listens, and nothing else is shown",
    "Android's notice says that Live is on",
    not_on_mac="It looks at Android's notice. Most scenes start with this button.",
)
def _with_the_button(play: stage.Stage) -> None:
    play.open_card()
    play.shoot("card")
    play.tap("Talk live")
    play.see_bubble("listening")
    play.shoot("listening")
    play.must_not_see("Ask Apollo")
    play.see_call("active")
    notice = play.shell("dumpsys notification --noredact")
    play.check("Android's notice that Live is on", passed="Live is on" in notice)


@domain.scene(
    "start-in-place",
    "The bubble goes back to where it was before the card opened, and listens there",
    not_on_mac="It drags to a place that only a phone's screen has.",
)
def _where_the_bubble_was(play: stage.Stage) -> None:
    play.script_hermes(lines.answers(lines.PARCEL_ANSWER))
    play.open_card()
    play.type_in_card(lines.PARCEL_REQUEST)
    play.see(lines.PARCEL_ANSWER)
    play.go_home()
    width, height = play.screen_size()
    play.drag_to(
        play.see_closed_bubble(_CHAT_BUBBLE),
        device_domain.Point(width // 5, height // 3),
    )
    play.pause(2)
    before = play.see_closed_bubble(_CHAT_BUBBLE).center
    play.shoot("before")
    play.start_live()
    play.pause(2)
    after = play.see(shared_stage.BUBBLE).center
    play.shoot("listening")
    play.check(
        f"the bubble on the left at the height of {before}, not at {after}",
        passed=after.x < width * 0.15
        and abs(after.y - before.y) <= _SAME_HEIGHT_PIXELS,
    )


@domain.shared_scene(
    "start-first-time",
    "The first tap explains where the voice goes, and Not now goes to "
    "the text field without a call",
    "Start Live asks for the microphone, and then the call starts",
)
def _for_the_first_time(play: shared_stage.SharedStage) -> None:
    play.set_introduced(value=False)
    play.forbid_microphone()
    play.restart_apollo()
    play.open_card()
    play.tap("Talk live")
    play.see("Talk live with Apollo")
    play.shoot("introduction")
    play.tap("Not now")
    play.see(shared_stage.BESIDE_FIELD)
    play.check("no call after Not now", passed=play.calls() == 0)
    play.tap("Talk live")
    play.tap("Start Live")
    play.allow_microphone_when_asked("permission")
    play.see_bubble("listening")
    play.shoot("listening")


@domain.scene(
    "start-renamed",
    "The card, the first-call text and the bubble use the agent's new name",
    "The voice is told that this is its name",
    "The lock screen asks to unlock with that name",
    not_on_mac="It uses Android's keyboard and looks at the lock screen.",
)
def _with_a_renamed_agent(play: stage.Stage) -> None:
    play.set_introduced(value=False)
    play.restart_apollo()
    play.name_agent("Jarvis")
    play.shoot("settings")
    play.restart_apollo()
    play.open_card()
    play.see("Ask Jarvis")
    play.shoot("card")
    play.tap("Talk live")
    play.see("Talk live with Jarvis")
    play.shoot("introduction")
    play.tap("Start Live")
    play.see("Jarvis Live, listening")
    play.see_call("active")
    play.check(
        "the voice to be told that it is Jarvis",
        passed=play.voice_instructions().startswith("You are Jarvis,"),
    )
    play.lock()
    play.hold_power()
    play.see("Unlock to ask Jarvis")
    play.shoot("locked")


@domain.shared_scene(
    "start-power-button",
    "With Open in Live, holding the power button starts a call without the card",
    "Holding it again ends the call and opens the card",
)
def _with_the_power_button(play: shared_stage.SharedStage) -> None:
    play.set_preference(app_preferences.OPENS_IN_LIVE, value=True)
    play.restart_apollo()
    play.call_assistant()
    play.see_bubble("listening")
    play.shoot("listening")
    play.must_not_see(shared_stage.BESIDE_FIELD)
    play.call_assistant()
    play.see(shared_stage.BESIDE_FIELD)
    play.see_no_bubble()
    play.shoot("card-instead")
    play.see_call("ended")


@domain.scene(
    "start-in-apollo",
    "With Open in Live, holding the power button in Apollo starts one there",
    "Where the bubble first appears, it leaves the text field free",
    not_on_mac="A computer's window leaves room beside the bubble.",
)
def _inside_apollo(play: stage.Stage) -> None:
    play.set_preference(app_preferences.OPENS_IN_LIVE, value=True)
    play.restart_apollo()
    play.open_apollo()
    play.see("Ask anything")
    play.hold_power()
    play.see_bubble("listening")
    play.shoot("listening")
    bubble, field = (
        play.see(shared_stage.BUBBLE).center,
        play.see("Ask anything").center,
    )
    play.check(
        f"the bubble at {bubble} above the text field at {field}",
        passed=bubble.y < field.y - 100,
    )


@domain.scene(
    "start-locked",
    "A locked device asks to unlock, and no call starts before that",
    not_on_mac="A Mac's shortcut does nothing while it is locked.",
)
def _on_a_locked_device(play: stage.Stage) -> None:
    play.set_preference(app_preferences.OPENS_IN_LIVE, value=True)
    play.restart_apollo()
    play.lock()
    play.hold_power()
    play.see("Unlock to ask Apollo")
    play.pause(8)
    play.shoot("locked")
    play.check("no call on a locked device", passed=play.calls() == 0)
    play.must_not_see(shared_stage.BUBBLE)


@domain.scene(
    "lock-during-call",
    "The call goes on while the device is locked, and the result is told",
    "The bubble is back after unlocking",
    not_on_mac="It unlocks with Android's PIN.",
)
def _while_locking_during_a_call(play: stage.Stage) -> None:
    play.script_voice(*lines.asks(lines.PARCEL_REQUEST))
    play.script_hermes(lines.works(10), lines.answers(lines.PARCEL_ANSWER))
    play.start_live()
    play.cue()
    play.wait_for_hermes_request(lines.PARCEL_REQUEST)
    play.lock()
    play.shoot("locked")
    play.hear(lines.PARCEL_ANSWER)
    play.see_call("active")
    play.unlock()
    play.see_bubble("listening")
    play.shoot("unlocked")


@domain.scene(
    "start-no-bubble",
    "The card says that Live needs its bubble, and no call starts",
    "Allow opens Android's setting",
    not_on_mac="Only Android asks whether an app may show a bubble.",
)
def _without_a_bubble(play: stage.Stage) -> None:
    play.allow_bubble(is_allowed=False)
    play.open_card()
    play.tap("Talk live")
    play.see("Live needs its bubble")
    play.shoot("notice")
    play.check("no call", passed=play.calls() == 0)
    play.tap("Allow")
    play.see("Display over other apps")
    play.shoot("setting")


@domain.scene(
    "start-no-microphone",
    "After refusing, the card says that Live needs the microphone",
    "After refusing twice, it leads to Android's settings",
    not_on_mac="macOS asks once, not twice. mac-no-microphone plays it.",
)
def _without_a_microphone(play: stage.Stage) -> None:
    play.forbid_microphone()
    play.restart_apollo()
    play.open_card()
    play.tap("Talk live")
    play.tap("Don\u2019t allow")
    play.see("Live needs the microphone")
    play.shoot("refused")
    play.tap("Allow")
    play.tap("Don\u2019t allow")
    play.see("Android keeps the microphone off for Apollo")
    play.shoot("blocked")
    play.see("Open settings")
    play.check("no call", passed=play.calls() == 0)


@domain.shared_scene(
    "start-used-up",
    "The card says that the voice is used up and when it is back",
    "Typing still works, and the microphone is free",
)
def _with_the_voice_used_up(play: shared_stage.SharedStage) -> None:
    play.use_up_voice(int(time.time()) + _TWO_HOURS)
    play.open_card()
    play.tap("Talk live")
    play.see("Your ChatGPT voice is used up")
    play.see("It\u2019s back")
    play.shoot("notice")
    play.see(shared_stage.BESIDE_FIELD)
    play.see_no_bubble()
    play.see_microphone_free()


@domain.shared_scene(
    "start-not-signed-in",
    "The card says how to sign Hermes in",
    "Try again starts a call once that is done",
)
def _without_a_sign_in(play: shared_stage.SharedStage) -> None:
    play.refuse_calls("not_signed_in")
    play.open_card()
    play.tap("Talk live")
    play.see("Hermes isn\u2019t signed in to ChatGPT")
    play.see("hermes auth add openai-codex")
    play.shoot("notice")
    play.tap("Try again")
    play.see_bubble("listening")
    play.shoot("listening")


@domain.shared_scene(
    "start-offline",
    "The card says that Live needs a connection",
    "Try again starts a call once the device is back online",
)
def _offline(play: shared_stage.SharedStage) -> None:
    play.set_offline(is_offline=True)
    play.open_card()
    play.tap("Talk live")
    play.see("Live needs a connection to Hermes")
    play.shoot("notice")
    play.set_offline(is_offline=False)
    play.pause(5)
    play.tap("Try again")
    play.see_bubble("listening")
    play.shoot("listening")


@domain.shared_scene(
    "start-given-up",
    "Stopping a call that is still starting means that none ever starts",
)
def _then_giving_up(play: shared_stage.SharedStage) -> None:
    play.script_voice(answers_after=_SLOW_ANSWER_SECONDS)
    play.open_card()
    play.tap("Talk live")
    play.tap("Stop starting Live")
    play.see("Talk live")
    play.pause(_SLOW_ANSWER_SECONDS)
    play.shoot("card")
    play.see_no_bubble()
    play.see_microphone_free()
    play.check(
        "no call afterwards",
        passed=play.calls() == 0 or play.call().state != "active",
    )


CHAPTER = domain.Chapter(
    "Starting",
    (
        _with_the_button,
        _where_the_bubble_was,
        _for_the_first_time,
        _with_a_renamed_agent,
        _with_the_power_button,
        _inside_apollo,
        _on_a_locked_device,
        _while_locking_during_a_call,
        _without_a_bubble,
        _without_a_microphone,
        _with_the_voice_used_up,
        _without_a_sign_in,
        _offline,
        _then_giving_up,
    ),
)
