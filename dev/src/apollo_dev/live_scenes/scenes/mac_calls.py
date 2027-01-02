from __future__ import annotations

from typing import TYPE_CHECKING

from apollo_dev.live_scenes import app_preferences, domain, lines

if TYPE_CHECKING:
    from apollo_dev.live_scenes import mac_stage

_LIVE_ON = "Live is on"
_PILOT_ON = "Pilot is on"
_HANG_UP = "Hang Up"
_STOP_PILOT = "Stop Pilot"
_QUIET_END = "Live hung up after 1 quiet minute"
_QUIET_SECONDS = 110
_MESSAGE_GONE_SECONDS = 5
_SCREEN_REQUEST = "What's on my screen right now?"
_SCREEN_ANSWER = "Your desktop is open."
_LOOKS_LATE_SECONDS = 20
_WORKING = r".*, working"


@domain.mac_scene(
    "mac-hang-up-menu",
    "The icon in the menu bar shows the call, and its menu hangs up",
    "After the call, the icon is as before",
)
def _in_the_menu_bar(play: mac_stage.MacStage) -> None:
    play.start_live()
    play.open_menu_bar_menu(_LIVE_ON)
    play.shoot("menu")
    play.choose_in_menu_bar(_HANG_UP)
    play.see_no_bubble()
    play.see_microphone_free()
    play.see_call("ended")
    play.see_no_call_in_menu_bar(_LIVE_ON)
    play.shoot("over")


@domain.mac_scene(
    "mac-stop-pilot-menu",
    "The icon in the menu bar shows Pilot, and its menu stops it",
)
def _pilot_in_the_menu_bar(play: mac_stage.MacStage) -> None:
    pilot = play.pilot()
    pilot.start()
    play.open_menu_bar_menu(_PILOT_ON)
    play.shoot("menu")
    play.choose_in_menu_bar(_STOP_PILOT)
    play.wait_until("that Pilot is off", lambda: not pilot.is_on())
    play.see_no_call_in_menu_bar(_PILOT_ON)
    play.shoot("over")


@domain.mac_scene(
    "mac-quiet-message",
    "A short message says that a quiet call ended, and goes by itself",
    "A click on it reaches the app behind, which keeps the keyboard",
)
def _quiet_message(play: mac_stage.MacStage) -> None:
    play.set_preference(app_preferences.QUIET_MINUTES, value=1)
    play.restart_apollo()
    play.start_live()
    play.open_page(f"{play.page.url}/computer")
    play.wait_until(
        "the message", lambda: play.sees(_QUIET_END), seconds=_QUIET_SECONDS
    )
    message = play.see(_QUIET_END)
    play.page.forget()
    play.touch(message.center)
    play.shoot("message")
    play.wait_until("that the page gets the click", lambda: bool(play.page.reports()))
    play.see_in_front("Safari")
    play.pause(_MESSAGE_GONE_SECONDS)
    play.must_not_see(_QUIET_END)


@domain.mac_scene(
    "mac-look-after-the-x",
    "Hermes still gets a picture of the screen after Pip went onto the X",
)
def _looking_after_the_x(play: mac_stage.MacStage) -> None:
    play.script_hermes(
        lines.works(_LOOKS_LATE_SECONDS),
        lines.uses("look_at_screen"),
        lines.answers(_SCREEN_ANSWER),
    )
    play.open_card()
    play.type_in_card(_SCREEN_REQUEST)
    play.wait_for_hermes_request(_SCREEN_REQUEST)
    play.press("escape")
    play.drag_to_the_x(play.see_closed_bubble(_WORKING))
    play.see_no_closed_bubble(_WORKING)
    play.shoot("dismissed")
    play.check(
        "that Hermes has not looked yet",
        passed=not play.hermes_was_asked(_SCREEN_REQUEST, lines.PICTURE_ARRIVED),
    )
    play.wait_until(
        "that Hermes gets the picture",
        lambda: play.hermes_was_asked(_SCREEN_REQUEST, lines.PICTURE_ARRIVED),
    )


CHAPTER = domain.Chapter(
    "Calls and looks on the Mac",
    (
        _in_the_menu_bar,
        _pilot_in_the_menu_bar,
        _quiet_message,
        _looking_after_the_x,
    ),
)
