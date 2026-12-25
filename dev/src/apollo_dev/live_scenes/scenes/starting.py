from __future__ import annotations

import time
from typing import TYPE_CHECKING

from apollo_dev.live_scenes import app_preferences, domain, lines

if TYPE_CHECKING:
    from apollo_dev.live_scenes import stage

_SLOW_ANSWER_SECONDS = 20
_TWO_HOURS = 2 * 60 * 60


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
    width, height = play.screen_size()
    center = play.see("Apollo Live").center
    play.check(
        f"the bubble in a bottom corner, not at {center}",
        passed=center.y > height * 0.85
        and (center.x < width * 0.15 or center.x > width * 0.85),
    )


def _for_the_first_time(play: stage.Stage) -> None:
    play.set_introduced(value=False)
    play.forbid_microphone()
    play.restart_apollo()
    play.open_card()
    play.tap("Talk live")
    play.see("Talk live with Apollo")
    play.shoot("introduction")
    play.tap("Not now")
    play.see("Ask Apollo")
    play.check("no call after Not now", passed=play.calls() == 0)
    play.tap("Talk live")
    play.tap("Start Live")
    play.see("While using the app")
    play.shoot("permission")
    play.tap("While using the app")
    play.see_bubble("listening")
    play.shoot("listening")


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


def _with_the_power_button(play: stage.Stage) -> None:
    play.set_preference(app_preferences.OPENS_IN_LIVE, value=True)
    play.restart_apollo()
    play.hold_power()
    play.see_bubble("listening")
    play.shoot("listening")
    play.must_not_see("Ask Apollo")
    play.hold_power()
    play.see("Ask Apollo")
    play.see_no_bubble()
    play.shoot("card-instead")
    play.see_call("ended")


def _inside_apollo(play: stage.Stage) -> None:
    play.set_preference(app_preferences.OPENS_IN_LIVE, value=True)
    play.restart_apollo()
    play.open_apollo()
    play.see("Ask anything")
    play.hold_power()
    play.see_bubble("listening")
    play.shoot("listening")
    bubble, field = play.see("Apollo Live").center, play.see("Ask anything").center
    play.check(
        f"the bubble at {bubble} above the text field at {field}",
        passed=bubble.y < field.y - 100,
    )


def _on_a_locked_phone(play: stage.Stage) -> None:
    play.set_preference(app_preferences.OPENS_IN_LIVE, value=True)
    play.restart_apollo()
    play.lock()
    play.hold_power()
    play.see("Unlock to ask Apollo")
    play.pause(8)
    play.shoot("locked")
    play.check("no call on a locked phone", passed=play.calls() == 0)
    play.must_not_see("Apollo Live")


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


def _with_the_voice_used_up(play: stage.Stage) -> None:
    play.use_up_voice(int(time.time()) + _TWO_HOURS)
    play.open_card()
    play.tap("Talk live")
    play.see("Your ChatGPT voice is used up")
    play.see("It\u2019s back")
    play.shoot("notice")
    play.see("Ask Apollo")
    play.see_no_bubble()
    play.see_microphone_free()


def _without_a_sign_in(play: stage.Stage) -> None:
    play.refuse_calls("not_signed_in")
    play.open_card()
    play.tap("Talk live")
    play.see("Hermes isn\u2019t signed in to ChatGPT")
    play.see("hermes auth add openai-codex")
    play.shoot("notice")
    play.tap("Try again")
    play.see_bubble("listening")
    play.shoot("listening")


def _offline(play: stage.Stage) -> None:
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


def _then_giving_up(play: stage.Stage) -> None:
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
        domain.Scene(
            "start-button",
            (
                "The empty text field has the Live button, and a tap closes the card",
                "The bubble listens in the bottom corner, and nothing else is shown",
                "Android's notice says that Live is on",
            ),
            _with_the_button,
        ),
        domain.Scene(
            "start-first-time",
            (
                (
                    "The first tap explains where the voice goes, and Not now goes to "
                    "the text field without a call"
                ),
                "Start Live asks for the microphone, and then the call starts",
            ),
            _for_the_first_time,
        ),
        domain.Scene(
            "start-renamed",
            (
                "The card, the first-call text and the bubble use the agent's new name",
                "The voice is told that this is its name",
                "The lock screen asks to unlock with that name",
            ),
            _with_a_renamed_agent,
        ),
        domain.Scene(
            "start-power-button",
            (
                (
                    "With Open in Live, holding the power button starts a call without "
                    "the card"
                ),
                "Holding it again ends the call and opens the card",
            ),
            _with_the_power_button,
        ),
        domain.Scene(
            "start-in-apollo",
            (
                (
                    "With Open in Live, holding the power button in Apollo starts one "
                    "there"
                ),
                "The bubble leaves the text field free",
            ),
            _inside_apollo,
        ),
        domain.Scene(
            "start-locked",
            ("A locked phone asks to unlock, and no call starts before that",),
            _on_a_locked_phone,
        ),
        domain.Scene(
            "lock-during-call",
            (
                "The call goes on while the phone is locked, and the result is told",
                "The bubble is back after unlocking",
            ),
            _while_locking_during_a_call,
        ),
        domain.Scene(
            "start-no-bubble",
            (
                "The card says that Live needs its bubble, and no call starts",
                "Allow opens Android's setting",
            ),
            _without_a_bubble,
        ),
        domain.Scene(
            "start-no-microphone",
            (
                "After refusing, the card says that Live needs the microphone",
                "After refusing twice, it leads to Android's settings",
            ),
            _without_a_microphone,
        ),
        domain.Scene(
            "start-used-up",
            (
                "The card says that the voice is used up and when it is back",
                "Typing still works, and the microphone is free",
            ),
            _with_the_voice_used_up,
        ),
        domain.Scene(
            "start-not-signed-in",
            (
                "The card says how to sign Hermes in",
                "Try again starts a call once that is done",
            ),
            _without_a_sign_in,
        ),
        domain.Scene(
            "start-offline",
            (
                "The card says that Live needs a connection",
                "Try again starts a call once the phone is back online",
            ),
            _offline,
        ),
        domain.Scene(
            "start-given-up",
            ("Stopping a call that is still starting means that none ever starts",),
            _then_giving_up,
        ),
    ),
)
