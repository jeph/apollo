from __future__ import annotations

from apollo_dev.live_scenes import app_preferences, domain, lines, mac_stage

# Leave time to click Mute without letting the offer expire.
_SLOW_ANSWER_SECONDS = 18
_LISTENS_SECONDS = 6
# What was said just before is still on its way, and macOS switches devices slowly.
_SETTLES_SECONDS = 2.0
_SILENT = 0.001
_AUDIBLE = 0.01


@domain.mac_scene(
    "mac-starts-muted",
    "A call muted while it starts sends only silence",
    "Unmute sends what the microphone hears",
)
def _starting_muted(play: mac_stage.MacStage) -> None:
    play.script_voice(lines.CUE, answers_after=_SLOW_ANSWER_SECONDS)
    play.hum()
    play.set_preference(app_preferences.OPENS_IN_LIVE, value=True)
    play.restart_apollo()
    play.call_assistant()
    # The sheet keeps Pip in his seat until the answer. Close it once the
    # offer has left Apollo, when closing it no longer cancels the call.
    play.see_call("connecting")
    play.press("escape")
    play.tap_beside_bubble("Mute")
    play.see_bubble("muted")
    play.check(
        "that the call is still starting", passed=play.call().state == "connecting"
    )
    play.see_call("active")
    _stay_silent(play, since=0.0)
    play.shoot("muted")
    _unmute(play)


@domain.mac_scene(
    "mac-mute-at-once",
    "Mute right after the start sends only silence from then on",
    "Unmute sends what the microphone hears",
)
def _muting_at_once(play: mac_stage.MacStage) -> None:
    play.script_voice(lines.CUE)
    play.hum()
    play.start_live()
    play.tap_beside_bubble("Mute")
    play.see_bubble("muted")
    _stay_silent(play, since=play.recorded_seconds() + _SETTLES_SECONDS)
    play.shoot("muted")
    _unmute(play)


@domain.mac_scene(
    "mac-other-microphone-muted",
    "Changing microphones ends a muted call without sending sound",
    "The card offers another call",
)
def _muted_with_another_microphone(play: mac_stage.MacStage) -> None:
    play.script_voice(lines.CUE)
    play.hum()
    play.start_live()
    play.see_microphone_used()
    _be_heard(play)
    play.tap_beside_bubble("Mute")
    play.see_bubble("muted")
    since = play.recorded_seconds() + _SETTLES_SECONDS
    _stay_silent(play, since=since)
    calls = play.calls()
    # From here on, only the other microphone hears anything.
    play.hum(mac_stage.OTHER_MICROPHONE)
    play.choose_microphone(mac_stage.OTHER_MICROPHONE)
    play.see_call("ended")
    play.see("Live ended because your microphone or speaker changed")
    play.see("Try again")
    play.check("no new call", passed=play.calls() == calls)
    play.check("still silent", passed=play.loudest_since(since) < _SILENT)
    play.shoot("microphone-changed")


@domain.mac_scene(
    "mac-no-microphone",
    "macOS asks for the microphone once",
    "After refusing, the card leads to the Mac's settings, and no call starts",
)
def _without_a_microphone(play: mac_stage.MacStage) -> None:
    play.forbid_microphone()
    play.restart_apollo()
    play.open_card()
    play.tap("Talk live")
    play.refuse_microphone_when_asked("question")
    play.see("keeps the microphone off for Apollo")
    play.see("Open settings")
    play.shoot("refused")
    play.check("no call", passed=play.calls() == 0)


def _unmute(play: mac_stage.MacStage) -> None:
    play.tap_beside_bubble("Unmute")
    play.see_bubble("listening")
    _be_heard(play)


def _be_heard(play: mac_stage.MacStage) -> None:
    since = play.recorded_seconds()
    play.wait_until(
        "that the voice hears the microphone",
        lambda: play.loudest_since(since) > _AUDIBLE,
    )


def _stay_silent(play: mac_stage.MacStage, since: float) -> None:
    play.wait_until(
        "enough of the call to judge",
        lambda: play.recorded_seconds() > since + _LISTENS_SECONDS,
    )
    loudest = play.loudest_since(since)
    play.check(f"silence while muted, not {loudest:.4f}", passed=loudest < _SILENT)


CHAPTER = domain.Chapter(
    "The Mac's microphone",
    (
        _without_a_microphone,
        _starting_muted,
        _muting_at_once,
        _muted_with_another_microphone,
    ),
)
