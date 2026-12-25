from __future__ import annotations

from apollo_dev.device import domain as device_domain
from apollo_dev.live_scenes import app_preferences, domain, lines, stage

_QUIET_SECONDS = 210
_STOPPED_WORK_SECONDS = 40
_QUIET_AT_LEAST_SECONDS = 115
_LONG_LOSS_SECONDS = 45
_SHORT_LOSS_SECONDS = 4


def _start_work(play: stage.Stage, seconds: int) -> None:
    play.script_voice(*lines.asks(lines.PARCEL_REQUEST))
    play.script_hermes(lines.works(seconds), lines.answers(lines.PARCEL_ANSWER))
    play.start_live()
    play.cue()
    play.wait_for_hermes_request(lines.PARCEL_REQUEST)


def _see_it_over(play: stage.Stage) -> None:
    play.see_no_bubble()
    play.see_microphone_free()
    call = play.see_call("ended")
    play.check(
        f"that the app ended the call, not {call.ended_by}",
        passed=call.ended_by == "client_request",
    )


def _stopping_work(play: stage.Stage) -> None:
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
        "that the droplet is gone", lambda: not play.sees("Hermes is working")
    )
    play.see_bubble("listening")
    play.shoot("stopped")
    play.pause(_STOPPED_WORK_SECONDS + 5)
    play.check("no result", passed=not play.given("New result from Hermes"))
    play.see_call("active")


def _muting(play: stage.Stage) -> None:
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


def _phone_call(play: stage.Stage) -> None:
    _start_work(play, 30)
    play.receive_phone_call()
    play.see_bubble("muted")
    play.shoot("in-phone-call")
    play.pause(35)
    play.check(
        "that nothing is told into the phone call",
        passed=play.heard(lines.PARCEL_ANSWER) == 0,
    )
    play.end_phone_call()
    play.hear(lines.PARCEL_ANSWER)
    play.shoot("told")


def _to_the_x(play: stage.Stage) -> None:
    play.start_live()
    play.drag_bubble_to_the_x()
    _see_it_over(play)
    play.shoot("over")


def _with_the_button(play: stage.Stage) -> None:
    play.start_live()
    during = play.see(stage.BUBBLE).center
    play.tap_beside_bubble("Hang up")
    _see_it_over(play)
    play.shoot("over")
    play.touch(during)
    play.see("Talk live")
    play.shoot("card")


def _in_the_notice(play: stage.Stage) -> None:
    play.start_live()
    play.shell("cmd statusbar expand-notifications")
    if not play.sees("Hang up"):
        play.tap_beside("Live is on", "Expand")
    play.shoot("notice")
    play.tap("Hang up")
    play.shell("cmd statusbar collapse")
    _see_it_over(play)


def _with_the_power_button(play: stage.Stage) -> None:
    _start_work(play, 5)
    play.hear(lines.PARCEL_ANSWER)
    play.hold_power()
    play.see(lines.PARCEL_ANSWER)
    play.shoot("card")
    _see_it_over(play)


def _with_work_left(play: stage.Stage) -> None:
    _start_work(play, 25)
    play.drag_bubble_to_the_x()
    _see_it_over(play)
    play.wait_until(
        "the result as unread in the chat", lambda: play.new_unread_chats() == 1
    )
    play.hold_power()
    play.see("All chats, something new")
    play.shoot("card")


def _when_quiet(play: stage.Stage) -> None:
    play.start_live()
    play.wait_until(
        "that the quiet call ends",
        lambda: play.call().state == "ended",
        _QUIET_SECONDS,
    )
    _see_it_over(play)
    play.shoot("over")
    seconds = play.call().audio.seconds
    play.check(
        f"two quiet minutes, not {seconds}", passed=seconds > _QUIET_AT_LEAST_SECONDS
    )


def _not_when_working(play: stage.Stage) -> None:
    _start_work(play, 150)
    play.pause(135)
    play.see_bubble("listening", "Hermes is working")
    play.shoot("still-on")
    play.see_call("active")


def _not_when_turned_off(play: stage.Stage) -> None:
    play.set_preference(app_preferences.HANGS_UP_WHEN_QUIET, value=False)
    play.restart_apollo()
    play.start_live()
    play.pause(150)
    play.see_bubble("listening")
    play.see_call("active")
    play.shoot("still-on")


def _when_killed(play: stage.Stage) -> None:
    _start_work(play, 30)
    play.kill_apollo()
    play.see_no_bubble()
    play.see_microphone_free()
    play.shoot("killed")
    play.pause(35)
    play.open_newest_chat()
    play.see(lines.PARCEL_ANSWER)
    play.shoot("chat")


def _short_loss(play: stage.Stage) -> None:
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


def _long_loss(play: stage.Stage) -> None:
    _start_work(play, 20)
    play.set_offline(is_offline=True)
    play.see("Live ended because the phone lost its connection", 2 * _LONG_LOSS_SECONDS)
    play.shoot("notice")
    play.see_no_bubble()
    play.see_microphone_free()
    play.set_offline(is_offline=False)
    play.see(lines.PARCEL_ANSWER, seconds=90)
    play.shoot("chat")


def _lost_by_openai(play: stage.Stage) -> None:
    play.script_voice(lines.CUE, lines.DROP)
    play.start_live()
    play.cue()
    play.see("Live lost its connection to OpenAI")
    play.shoot("notice")
    play.see_no_bubble()
    play.see_microphone_free()


def _too_long(play: stage.Stage) -> None:
    play.script_voice(lines.CUE, lines.ends("expired"))
    play.start_live()
    play.cue()
    play.see("This call got as long as OpenAI allows")
    play.shoot("notice")
    play.see_no_bubble()
    play.see_microphone_free()


def _moving_the_bubble(play: stage.Stage) -> None:
    play.start_live()
    width, height = play.screen_size()
    play.drag_bubble(device_domain.Point(width // 5, height // 3))
    play.pause(2)
    center = play.see("Apollo Live").center
    play.check(
        f"the bubble at the left edge, not at {center}", passed=center.x < width * 0.15
    )
    play.shoot("moved")
    play.shell("am start -W -a android.intent.action.SHOW_ALARMS")
    play.turn_phone(is_sideways=True)
    play.pause(2)
    play.see_bubble("listening")
    play.shoot("rotated")
    play.turn_phone(is_sideways=False)
    play.see_call("active")


def _opening_apollo(play: stage.Stage) -> None:
    _start_work(play, 30)
    play.open_apollo()
    play.see("Ask")
    play.shoot("apollo")
    play.see_bubble("listening")
    play.hear(lines.PARCEL_ANSWER)
    play.go_home()
    play.see_bubble("listening")
    play.see_call("active")


CHAPTER = domain.Chapter(
    "Stopping, hanging up and interruptions",
    (
        domain.Scene(
            "stop-work",
            (
                "When the user says to stop, the work ends and the droplet goes",
                "The call goes on and no result is told",
            ),
            _stopping_work,
        ),
        domain.Scene(
            "mute",
            (
                "A tap on the bubble brings up its buttons, and another folds them",
                "Mute mutes, and Unmute listens again",
                "A result is still told while muted",
            ),
            _muting,
        ),
        domain.Scene(
            "phone-call",
            (
                "A phone call mutes Live, and nothing is told into it",
                "The result is told after the phone call",
            ),
            _phone_call,
        ),
        domain.Scene(
            "move-and-rotate",
            (
                "The bubble goes to the edge where it is dropped",
                "The call goes on when the phone is turned",
            ),
            _moving_the_bubble,
        ),
        domain.Scene(
            "open-apollo",
            ("The call goes on when Apollo is opened and left again",),
            _opening_apollo,
        ),
        domain.Scene(
            "hang-up-x",
            ("Dragging the bubble to the X ends the call and frees the microphone",),
            _to_the_x,
        ),
        domain.Scene(
            "hang-up-button",
            (
                "Hang up beside the bubble ends the call and frees the microphone",
                "The bubble stays in its place, and a tap opens the card",
            ),
            _with_the_button,
        ),
        domain.Scene(
            "hang-up-notice",
            ("Hang up in Android's notice ends the call",),
            _in_the_notice,
        ),
        domain.Scene(
            "hang-up-power-button",
            ("Holding the power button ends the call and opens its chat in the card",),
            _with_the_power_button,
        ),
        domain.Scene(
            "hang-up-before-result",
            (
                "Hermes goes on after the call ended",
                "The result is unread, and the card marks All chats",
            ),
            _with_work_left,
        ),
        domain.Scene(
            "hang-up-quiet",
            ("A call where nobody talks ends by itself after two minutes",),
            _when_quiet,
        ),
        domain.Scene(
            "quiet-while-working",
            ("A quiet call goes on while Hermes works",),
            _not_when_working,
        ),
        domain.Scene(
            "quiet-turned-off",
            ("With the setting off, a quiet call goes on",),
            _not_when_turned_off,
        ),
        domain.Scene(
            "app-killed",
            (
                "Bubble and microphone are gone at once",
                "The result waits in the chat",
            ),
            _when_killed,
        ),
        domain.OpenScene(
            "app-swiped-away",
            ("Swiping Apollo out of the recent apps keeps the call and its bubble",),
            "By hand: the launcher's recent apps have no stable place to swipe",
        ),
        domain.OpenScene(
            "hang-up-talkback",
            ("The bubble's TalkBack actions mute, share, open the chat and hang up",),
            "By hand: TalkBack's menu needs its own gestures",
        ),
        domain.Scene(
            "connection-short-loss",
            ("After a few seconds offline the same call goes on and tells the result",),
            _short_loss,
        ),
        domain.Scene(
            "connection-long-loss",
            (
                "The card says that the phone lost its connection",
                "Once online, the result is in that chat",
            ),
            _long_loss,
        ),
        domain.Scene(
            "connection-lost-by-openai",
            ("The card says that Live lost its connection to OpenAI",),
            _lost_by_openai,
        ),
        domain.Scene(
            "call-too-long",
            ("The card says that the call got as long as OpenAI allows",),
            _too_long,
        ),
    ),
)
