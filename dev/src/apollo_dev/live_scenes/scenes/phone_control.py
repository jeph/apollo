from __future__ import annotations

from typing import TYPE_CHECKING

from apollo_dev.device import domain as device_domain
from apollo_dev.live_scenes import domain, lines

if TYPE_CHECKING:
    from apollo_dev.live_scenes import stage

_REQUEST = "Open the clock for me."
_ANSWER = "The clock is open, and your alarms are on the first page."
_PILL = "Apollo phone control"
_RESUME_FROM_RIGHT = 0.4
_STOP_FROM_RIGHT = 0.08
_WORK_SECONDS = 25


def _start_controlling(play: stage.Stage) -> None:
    play.allow_phone_control()
    play.script_voice(*lines.asks(_REQUEST))
    play.script_hermes(
        lines.uses("phone_open_app", app="Clock"),
        lines.works(_WORK_SECONDS),
        lines.uses("phone_open_app", app="Clock"),
        lines.answers(_ANSWER),
    )
    play.start_live()
    play.cue()
    play.wait_until("the phone control bar", lambda: bool(_bar(play)))
    play.shoot("controlling")


def _bar(play: stage.Stage) -> tuple[int, int, int, int] | None:
    width, _ = play.screen_size()
    bars = [
        frame
        for frame in play.windows_called(_PILL)
        if frame[2] - frame[0] > width // 2 and frame[3] - frame[1] < width // 2
    ]
    return bars[0] if bars else None


def _touch_bar(play: stage.Stage, from_right: float) -> None:
    bar = _bar(play)
    if bar is None:
        msg = "Expected the phone control bar."
        raise domain.SceneFailedError(msg)
    left, top, right, bottom = bar
    play.touch(
        device_domain.Point(
            round(right - (right - left) * from_right), (top + bottom) // 2
        )
    )


def _touch_the_screen(play: stage.Stage) -> None:
    width, height = play.screen_size()
    play.touch(device_domain.Point(width // 2, height // 2))


def _to_the_end(play: stage.Stage) -> None:
    _start_controlling(play)
    play.hear(_ANSWER)
    play.wait_until("that the bar is gone", lambda: not _bar(play))
    play.shoot("told")
    play.see_call("active")


def _pausing(play: stage.Stage) -> None:
    _start_controlling(play)
    _touch_the_screen(play)
    play.pause(3)
    play.shoot("paused")
    play.pause(_WORK_SECONDS + 5)
    play.check("that Hermes waits while paused", passed=not play.given(_ANSWER))
    play.see_call("active")
    _touch_bar(play, _RESUME_FROM_RIGHT)
    play.hear(_ANSWER)
    play.shoot("told")


def _stopping(play: stage.Stage) -> None:
    _start_controlling(play)
    _touch_bar(play, _STOP_FROM_RIGHT)
    play.wait_until("that the bar is gone", lambda: not _bar(play))
    play.shoot("stopped")
    play.hear(_ANSWER)
    play.check(
        "that Hermes's next step on the phone was refused",
        passed=play.hermes_was_asked("the user tapped Stop"),
    )
    play.see_call("active")


CHAPTER = domain.Chapter(
    "Phone control during a call",
    (
        domain.Scene(
            "control-phone",
            (
                "The bar with Stop is on the screen while Hermes uses the phone",
                "The call goes on, the result is told and the bar goes",
            ),
            _to_the_end,
        ),
        domain.Scene(
            "control-pause",
            (
                "A touch pauses Hermes, and the bar offers Resume and Stop",
                "Hermes waits until Resume, then the result is told",
            ),
            _pausing,
        ),
        domain.Scene(
            "control-stop",
            (
                "Stop keeps Hermes off the phone until the user asks something new",
                "Hermes still answers, and the call goes on",
            ),
            _stopping,
        ),
    ),
)
