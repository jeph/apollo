from __future__ import annotations

from typing import TYPE_CHECKING

from apollo_dev.device import domain as device_domain
from apollo_dev.live_scenes import domain, lines

if TYPE_CHECKING:
    from apollo_dev.live_scenes import stage

_REQUEST = "Open the clock for me."
_ANSWER = "The clock is open, and your alarms are on the first page."
_RESUME_FROM_RIGHT = 0.4
_WORK_SECONDS = 25


def _start_controlling(play: stage.Stage) -> None:
    play.allow_android_control()
    play.script_voice(*lines.asks(_REQUEST))
    play.script_hermes(
        lines.uses("mobile_open_app", app="Clock"),
        lines.works(_WORK_SECONDS),
        lines.uses("mobile_open_app", app="Clock"),
        lines.answers(_ANSWER),
    )
    play.start_live()
    play.cue()
    play.wait_until("the mobile control bar", lambda: bool(play.control_bar()))
    play.shoot("controlling")


def _touch_the_screen(play: stage.Stage) -> None:
    width, height = play.screen_size()
    play.touch(device_domain.Point(width // 2, height // 2))


@domain.scene(
    "control-device",
    "The bar with Stop is on the screen while Hermes uses the device",
    "The call goes on, the result is told and the bar goes",
)
def _to_the_end(play: stage.Stage) -> None:
    _start_controlling(play)
    play.hear(_ANSWER)
    play.wait_until("that the bar is gone", lambda: not play.control_bar())
    play.shoot("told")
    play.see_call("active")


@domain.scene(
    "control-pause",
    "A touch pauses Hermes, and the bar offers Resume and Stop",
    "Hermes waits until Resume, then the result is told",
)
def _pausing(play: stage.Stage) -> None:
    _start_controlling(play)
    _touch_the_screen(play)
    play.pause(3)
    play.shoot("paused")
    play.pause(_WORK_SECONDS + 5)
    play.check("that Hermes waits while paused", passed=not play.given(_ANSWER))
    play.see_call("active")
    play.touch_control_bar(_RESUME_FROM_RIGHT)
    play.hear(_ANSWER)
    play.shoot("told")


@domain.scene(
    "control-stop",
    "Stop keeps Hermes off the device until the user asks something new",
    "Hermes still answers, and the call goes on",
)
def _stopping(play: stage.Stage) -> None:
    _start_controlling(play)
    play.touch_control_bar()
    play.wait_until("that the bar is gone", lambda: not play.control_bar())
    play.shoot("stopped")
    play.hear(_ANSWER)
    play.check(
        "that Hermes's next step on the device was refused",
        passed=play.hermes_was_asked("the user tapped Stop"),
    )
    play.see_call("active")


CHAPTER = domain.Chapter(
    "Mobile control during a call",
    (_to_the_end, _pausing, _stopping),
    not_on_mac="Hermes only controls Android devices.",
)
