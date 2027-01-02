from __future__ import annotations

from typing import TYPE_CHECKING

from apollo_dev.device import domain as device_domain
from apollo_dev.live_scenes import app_preferences, domain, lines

if TYPE_CHECKING:
    from apollo_dev.live_scenes import stage

_PIP = r"Apollo(, .*)?"
_NEWS = r"Apollo, something new"
_WORKING = r".*, working"
_HAT = "Beanie"
_HAT_SEARCH = "bean"
_STORED_HAT = "beanie"
_HIGH = 1 / 4


def _keep_pip(play: stage.Stage) -> None:
    play.set_preference(app_preferences.KEEPS_BUBBLE, value=True)
    play.restart_apollo()


@domain.scene(
    "sheet-closed-while-working",
    "Typed in the sheet, a question goes on after it is closed, and Pip thinks",
    "Pip says that there is news, and a tap shows the answer",
)
def _close_while_working(play: stage.Stage) -> None:
    play.script_hermes(lines.works(40), lines.answers(lines.PARCEL_ANSWER))
    play.open_card()
    play.type_in_card(lines.PARCEL_REQUEST)
    play.wait_for_hermes_request(lines.PARCEL_REQUEST)
    play.go_home()
    play.see_closed_bubble(_WORKING)
    play.shoot("working")
    news = play.see_closed_bubble(_NEWS)
    play.shoot("news")
    play.touch(news.center)
    play.see(lines.PARCEL_ANSWER)
    play.shoot("answer")


@domain.scene(
    "pip-at-both-edges",
    "Pip goes to the edge where he is dropped, left and right",
    "He is back there after the sheet was open",
)
def _both_edges(play: stage.Stage) -> None:
    _keep_pip(play)
    width, height = play.screen_size()
    for side, across in (("left", 1 / 4), ("right", 3 / 4)):
        pip = play.see_closed_bubble(_PIP)
        target = device_domain.Point(round(width * across), round(height * _HIGH))
        play.drag_to(pip, target)
        play.pause(2)
        dropped = play.see_closed_bubble(_PIP).center
        is_left = dropped.x < width // 2
        play.check(f"Pip at the {side}", passed=is_left == (side == "left"))
        play.shoot(side)
        play.open_card()
        play.shoot(f"{side}-sheet")
        play.go_home()
        after = play.see_closed_bubble(_PIP).center
        play.check(f"Pip at {dropped} again, at {after}", passed=after == dropped)


@domain.scene(
    "pip-hat", "A hat chosen in the settings is on Pip at once, and in the sheet"
)
def _choose_hat(play: stage.Stage) -> None:
    _keep_pip(play)
    play.open_apollo()
    for label in (
        "Conversations",
        "Settings",
        "Assistant",
        "Pip\N{RIGHT SINGLE QUOTATION MARK}s hat",
    ):
        play.tap(label)
    play.tap("Search hats")
    play.shell(f"input text {_HAT_SEARCH}")
    play.tap(_HAT)
    play.wait_until("that Pip wears it", lambda: play.wears(_STORED_HAT))
    play.shoot("chosen")
    play.go_home()
    play.see_closed_bubble(_PIP)
    play.shoot("edge")
    play.open_card()
    play.shoot("sheet")


@domain.scene(
    "restart",
    "After a restart of the device, the power button opens the sheet",
    "If he is kept on the screen, Pip is at the edge again",
)
def _restart(play: stage.Stage) -> None:
    _keep_pip(play)
    play.see_closed_bubble(_PIP)
    play.restart_device()
    play.open_card()
    play.shoot("sheet")
    play.go_home()
    play.see_closed_bubble(_PIP)
    play.shoot("edge")


CHAPTER = domain.Chapter(
    "Pip and the sheet without a call",
    (_close_while_working, _both_edges, _choose_hat, _restart),
    not_on_mac="Not written for the Mac yet, and not about Live.",
)
