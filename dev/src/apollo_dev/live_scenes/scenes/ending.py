from __future__ import annotations

from apollo_dev.device import domain as device_domain
from apollo_dev.live_scenes import (
    app_preferences,
    domain,
    lines,
    shared_stage,
    stage,
)

_QUIET_SECONDS = 110
_STOPPED_WORK_SECONDS = 40
_QUIET_AT_LEAST_SECONDS = 55
_LONG_LOSS_SECONDS = 45
_SHORT_LOSS_SECONDS = 4
# Android itself names the button of a call's notice.
_HANG_UP_IN_NOTICE = "Hang Up"


def _start_work(play: shared_stage.SharedStage, seconds: int) -> None:
    play.script_voice(*lines.asks(lines.PARCEL_REQUEST))
    play.script_hermes(lines.works(seconds), lines.answers(lines.PARCEL_ANSWER))
    play.start_live()
    play.cue()
    play.wait_for_hermes_request(lines.PARCEL_REQUEST)


def _choose_one_quiet_minute(play: shared_stage.SharedStage) -> None:
    play.set_preference(app_preferences.QUIET_MINUTES, value=1)
    play.restart_apollo()


def _wait_for_quiet_end(play: shared_stage.SharedStage) -> None:
    play.wait_until(
        "that the quiet call ends",
        lambda: play.call().state == "ended",
        _QUIET_SECONDS,
    )


def _hang_up_in_the_notice(play: shared_stage.SharedStage, picture: str) -> None:
    play.see("Live is on")
    if not play.sees(_HANG_UP_IN_NOTICE):
        play.tap_beside("Live is on", "Expand")
    play.see(_HANG_UP_IN_NOTICE)
    play.shoot(picture)
    play.tap(_HANG_UP_IN_NOTICE)


def _see_it_over(play: shared_stage.SharedStage) -> None:
    play.see_no_bubble()
    play.see_microphone_free()
    call = play.see_call("ended")
    play.check(
        f"that the app ended the call, not {call.ended_by}",
        passed=call.ended_by == "client_request",
    )


@domain.shared_scene(
    "stop-work",
    "When the user says to stop, Hermes stops working",
    "The call goes on and no result is told",
)
def _stopping_work(play: shared_stage.SharedStage) -> None:
    play.script_voice(
        *lines.asks(lines.PARCEL_REQUEST),
        lines.CUE,
        lines.user_says("Stop everything."),
        lines.voice_says(lines.STOP_PHRASE),
    )
    play.script_hermes(
        lines.works(_STOPPED_WORK_SECONDS), lines.answers(lines.PARCEL_ANSWER)
    )
    play.start_live()
    play.cue()
    play.see_bubble("Hermes is working")
    play.wait_for_hermes_request(lines.PARCEL_REQUEST)
    play.cue()
    play.wait_until(
        "that Hermes no longer works", lambda: not play.sees("Hermes is working")
    )
    play.see_bubble("listening")
    play.shoot("stopped")
    play.pause(_STOPPED_WORK_SECONDS + 5)
    play.check("no result", passed=not play.given("New result from Hermes"))
    play.see_call("active")


@domain.shared_scene(
    "mute",
    "A tap on the bubble brings up its buttons, and another folds them",
    "Mute mutes, and Unmute listens again",
    "A result is still told while muted",
)
def _muting(play: shared_stage.SharedStage) -> None:
    _start_work(play, 30)
    play.tap_bubble()
    play.see("Mute")
    play.shoot("buttons")
    play.tap_bubble()
    play.must_not_see("Mute")
    play.tap_beside_bubble("Mute")
    play.see_bubble("muted")
    play.shoot("muted")
    play.hear(lines.PARCEL_ANSWER)
    play.see_bubble("muted")
    play.tap_beside_bubble("Unmute")
    play.see_bubble("listening")
    play.shoot("listening")


@domain.scene(
    "phone-call",
    "A phone call puts Live on hold, and nothing is told into it",
    "The result is told after the phone call",
    not_on_mac="A Mac in a VM gets no phone calls.",
)
def _phone_call(play: stage.Stage) -> None:
    _start_work(play, 30)
    play.receive_phone_call()
    play.see_bubble("on hold")
    play.shoot("in-phone-call")
    play.pause(35)
    play.check(
        "that nothing is told into the phone call",
        passed=play.heard(lines.PARCEL_ANSWER) == 0,
    )
    play.end_phone_call()
    play.hear(lines.PARCEL_ANSWER)
    play.shoot("told")


@domain.shared_scene(
    "hang-up-x", "Dragging the bubble to the X ends the call and frees the microphone"
)
def _to_the_x(play: shared_stage.SharedStage) -> None:
    play.start_live()
    play.drag_bubble_to_the_x()
    _see_it_over(play)
    play.shoot("over")


@domain.shared_scene(
    "hang-up-button",
    "Hang up beside the bubble ends the call and frees the microphone",
    "The bubble stays in its place, and a tap opens the card",
)
def _with_the_button(play: shared_stage.SharedStage) -> None:
    play.start_live()
    during = play.see(shared_stage.BUBBLE).center
    play.tap_beside_bubble("Hang up")
    _see_it_over(play)
    play.shoot("over")
    play.touch(during)
    play.see("Talk live")
    play.shoot("card")


@domain.scene(
    "hang-up-notice",
    "Hang up in Android's notice ends the call",
    not_on_mac="Only Android has a notice for a call.",
)
def _in_the_notice(play: stage.Stage) -> None:
    play.start_live()
    play.shell("cmd statusbar expand-notifications")
    _hang_up_in_the_notice(play, "notice")
    play.shell("cmd statusbar collapse")
    _see_it_over(play)


@domain.scene(
    "hang-up-locked",
    "Hang up on the lock screen ends the call without unlocking",
    "That works too when the device hides private notifications",
    not_on_mac="A Mac's lock screen has no button for a call.",
)
def _on_the_lock_screen(play: stage.Stage) -> None:
    play.hide_private_notifications(is_hidden=True)
    play.start_live()
    play.lock()
    play.see("Live is on")
    play.shoot("locked")
    _hang_up_in_the_notice(play, "locked-button")
    _see_it_over(play)
    play.shoot("over")
    play.check(
        "that the device is still locked",
        passed="deviceLocked=1" in play.shell("dumpsys trust"),
    )


@domain.shared_scene(
    "hang-up-power-button",
    "Holding the power button ends the call and opens its chat in the card",
)
def _with_the_power_button(play: shared_stage.SharedStage) -> None:
    _start_work(play, 5)
    play.hear(lines.PARCEL_ANSWER)
    play.call_assistant()
    play.see(lines.PARCEL_ANSWER)
    play.shoot("card")
    _see_it_over(play)


@domain.shared_scene(
    "hang-up-before-result",
    "Hermes goes on after the call ended",
    "The result is unread, and the card marks All chats",
)
def _with_work_left(play: shared_stage.SharedStage) -> None:
    _start_work(play, 25)
    play.drag_bubble_to_the_x()
    _see_it_over(play)
    play.wait_until(
        "the result as unread in the chat", lambda: play.new_unread_chats() == 1
    )
    play.call_assistant()
    play.see("All chats, something new")
    play.shoot("card")


@domain.shared_scene(
    "hang-up-quiet",
    "A call where nobody talks ends by itself after the minute that was chosen",
    "A short message says so",
)
def _when_quiet(play: shared_stage.SharedStage) -> None:
    _choose_one_quiet_minute(play)
    play.start_live()
    _wait_for_quiet_end(play)
    play.shoot("over")
    _see_it_over(play)
    seconds = play.call().audio.seconds
    play.check(
        f"one quiet minute, not {seconds}", passed=seconds > _QUIET_AT_LEAST_SECONDS
    )


@domain.scene(
    "hang-up-quiet-in-place",
    "A quiet call ends by itself, and the bubble stays where it was dropped",
    "A tap on it opens the chat of the call",
    not_on_mac="It drags to a place that only a phone's screen has.",
)
def _when_quiet_in_place(play: stage.Stage) -> None:
    _choose_one_quiet_minute(play)
    _start_work(play, 5)
    play.hear(lines.PARCEL_ANSWER)
    width, height = play.screen_size()
    play.drag_bubble(device_domain.Point(width - 1, height // 3))
    play.pause(2)
    during = play.see(shared_stage.BUBBLE).center
    play.shoot("dropped")
    _wait_for_quiet_end(play)
    _see_it_over(play)
    play.shoot("over")
    play.touch(during)
    play.see(lines.PARCEL_ANSWER)
    play.shoot("card")


@domain.shared_scene("quiet-while-working", "A quiet call goes on while Hermes works")
def _not_when_working(play: shared_stage.SharedStage) -> None:
    _start_work(play, 150)
    play.pause(135)
    play.see_bubble("listening", "Hermes is working")
    play.shoot("still-on")
    play.see_call("active")


@domain.shared_scene("quiet-turned-off", "With the setting off, a quiet call goes on")
def _not_when_turned_off(play: shared_stage.SharedStage) -> None:
    play.set_preference(app_preferences.QUIET_MINUTES, value=app_preferences.NEVER)
    play.restart_apollo()
    play.start_live()
    play.pause(150)
    play.see_bubble("listening")
    play.see_call("active")
    play.shoot("still-on")


@domain.shared_scene(
    "app-killed",
    "Bubble and microphone are gone at once",
    "The result waits in the chat",
)
def _when_killed(play: shared_stage.SharedStage) -> None:
    _start_work(play, 30)
    play.kill_apollo()
    play.see_no_bubble()
    play.see_microphone_free()
    play.shoot("killed")
    play.pause(35)
    play.open_newest_chat()
    play.see(lines.PARCEL_ANSWER)
    play.shoot("chat")


@domain.shared_scene(
    "connection-short-loss",
    "After a few seconds offline the same call goes on and tells the result",
)
def _short_loss(play: shared_stage.SharedStage) -> None:
    # The fake voice stays on the lost path and gives up after half a minute.
    _start_work(play, 12)
    play.set_offline(is_offline=True)
    play.pause(_SHORT_LOSS_SECONDS)
    play.shoot("offline")
    play.set_offline(is_offline=False)
    play.hear(lines.PARCEL_ANSWER, seconds=90)
    play.see_bubble("listening")
    play.check("still the same call", passed=play.calls() == 1)
    play.shoot("told")


@domain.shared_scene(
    "connection-long-loss",
    "The card says that the device lost its connection",
    "Once online, the result is in that chat",
)
def _long_loss(play: shared_stage.SharedStage) -> None:
    _start_work(play, 20)
    play.set_offline(is_offline=True)
    play.see("Live ended because the ", 2 * _LONG_LOSS_SECONDS)
    play.shoot("notice")
    play.see_no_bubble()
    play.see_microphone_free()
    play.set_offline(is_offline=False)
    play.see(lines.PARCEL_ANSWER, seconds=90)
    play.shoot("chat")


@domain.shared_scene(
    "connection-lost-by-openai", "The card says that Live lost its connection to OpenAI"
)
def _lost_by_openai(play: shared_stage.SharedStage) -> None:
    play.script_voice(lines.CUE, lines.DROP)
    play.start_live()
    play.cue()
    play.see("Live lost its connection to OpenAI")
    play.shoot("notice")
    play.see_no_bubble()
    play.see_microphone_free()


@domain.shared_scene(
    "call-too-long", "The card says that the call got as long as OpenAI allows"
)
def _too_long(play: shared_stage.SharedStage) -> None:
    play.script_voice(lines.CUE, lines.ends("expired"))
    play.start_live()
    play.cue()
    play.see("This call got as long as OpenAI allows")
    play.shoot("notice")
    play.see_no_bubble()
    play.see_microphone_free()


@domain.scene(
    "move-and-rotate",
    "The bubble goes to the edge where it is dropped",
    "The call goes on when the device is turned",
    not_on_mac="Nobody turns a computer.",
)
def _moving_the_bubble(play: stage.Stage) -> None:
    play.start_live()
    width, height = play.screen_size()
    play.drag_bubble(device_domain.Point(width // 5, height // 3))
    play.pause(2)
    center = play.see(shared_stage.BUBBLE).center
    play.check(
        f"the bubble at the left edge, not at {center}", passed=center.x < width * 0.15
    )
    play.shoot("moved")
    play.shell("am start -W -a android.intent.action.SHOW_ALARMS")
    play.turn_device(is_sideways=True)
    play.pause(2)
    play.see_bubble("listening")
    play.shoot("rotated")
    play.turn_device(is_sideways=False)
    play.see_call("active")


@domain.shared_scene(
    "open-apollo", "The call goes on when Apollo is opened and left again"
)
def _opening_apollo(play: shared_stage.SharedStage) -> None:
    _start_work(play, 30)
    play.open_apollo()
    play.see(shared_stage.BESIDE_FIELD)
    play.shoot("apollo")
    play.see_bubble("listening")
    play.hear(lines.PARCEL_ANSWER)
    play.go_home()
    play.see_bubble("listening")
    play.see_call("active")


CHAPTER = domain.Chapter(
    "Stopping, hanging up and interruptions",
    (
        _stopping_work,
        _muting,
        _phone_call,
        _moving_the_bubble,
        _opening_apollo,
        _to_the_x,
        _with_the_button,
        _in_the_notice,
        _on_the_lock_screen,
        _with_the_power_button,
        _with_work_left,
        _when_quiet,
        _when_quiet_in_place,
        _not_when_working,
        _not_when_turned_off,
        _when_killed,
        domain.OpenScene(
            "app-swiped-away",
            ("Swiping Apollo out of the recent apps keeps the call and its bubble",),
            "By hand: the launcher's recent apps have no stable place to swipe",
        ),
        domain.OpenScene(
            "hang-up-talkback",
            ("The bubble's TalkBack actions mute, open the chat and hang up",),
            "By hand: TalkBack's menu needs its own gestures",
        ),
        _short_loss,
        _long_loss,
        _lost_by_openai,
        _too_long,
    ),
)
