from __future__ import annotations

from typing import TYPE_CHECKING, override

from apollo_dev.live_scenes import cockpit, shared_stage

if TYPE_CHECKING:
    from apollo_dev.device import domain as device_domain
    from apollo_dev.live_scenes import domain, mac_stage, orders

_ON = "Pilot is on"
_STOP = "Stop Pilot"
_AGREE = "Do it now"
_DECLINE = "Cancel"
_START = "Start Pilot"
_TRY_AGAIN = "Try again"


class MacCockpit(cockpit.Cockpit):
    """Pilot in Safari on a Mac."""

    command_key = "cmd"
    device = "Mac"
    pixels_per_point = 2

    def __init__(self, play: mac_stage.MacStage) -> None:
        super().__init__(play)
        self._play: mac_stage.MacStage = play

    @override
    def is_on(self) -> bool:
        return self._play.sees(_ON)

    @override
    def stop(self) -> None:
        self._play.tap(_STOP)

    @override
    def asks(self) -> bool:
        return self._play.sees(_DECLINE)

    @override
    def answer(self, *, may_go_on: bool) -> None:
        self._play.tap(_AGREE if may_go_on else _DECLINE)

    def look_again(self) -> None:
        """Find the page once more, after it or the display has changed."""
        self._screen = self._play.screen_size()
        self._play.page.forget()
        self._find_page()
        self._play.pause(shared_stage.BRIEF_SECONDS)
        self._play.page.forget()

    def spot_on(
        self, point: device_domain.Point, screen: tuple[int, int]
    ) -> orders.Spot:
        """Say where Skydive sees this point once the display has got this size.

        His picture keeps its size during a session, with the display in its middle.
        """
        width, height = screen
        picture_width, picture_height = self._picture_size()
        scale = min(picture_width / width, picture_height / height)
        left = (picture_width - width * scale) / 2
        top = (picture_height - height * scale) / 2
        return round(left + point.x * scale), round(top + point.y * scale)

    def try_again(self, *steps: orders.Step) -> None:
        """Start another session from what the sheet says about the last one."""
        self._play.page.forget()
        self._start_by(lambda: self._play.tap(_TRY_AGAIN), *steps)

    def banner(self) -> device_domain.Point:
        return self._play.see(_ON).center

    def stop_button(self) -> device_domain.Point:
        return self._play.see(_STOP).center

    def banner_frame(self) -> domain.Frame:
        """Find its window, which is a little larger than what is seen of it."""
        at = self.banner()
        around = (it for it in self._play.floating_windows() if it.contains(at))
        return min(around, key=lambda it: it.width * it.height)

    def drag_banner(self, target: device_domain.Point) -> None:
        self._play.drag_to(self._play.see(_ON), target)

    def can_agree(self) -> bool:
        return self._play.sees(_AGREE)

    @override
    def _open_browser(self) -> None:
        self._play.open_page(f"{self._play.page.url}/computer")

    @override
    def _start_pilot(self) -> None:
        self._play.call_assistant()
        self._play.see(_START)
        self._play.page.forget()
        self._play.tap(_START)

    @override
    def _see_card_closed(self) -> None:
        self._play.wait_until(
            "that the sheet has closed",
            lambda: not self._play.sees(shared_stage.BESIDE_FIELD),
        )

    @override
    def _see_nothing_left(self) -> None:
        self._play.wait_until("that Pilot's ink is gone", lambda: not self._has_ink())
        self._play.wait_until("that Pilot's card is gone", lambda: not self.asks())
        self._play.see_nothing_held()

    def _has_ink(self) -> bool:
        """Look for its window, which covers the whole screen, or did when it opened."""
        screens = (self._screen, self._play.screen_size())
        return any(
            (it.width, it.height) in screens for it in self._play.floating_windows()
        )

    @override
    def _picture_size(self) -> tuple[int, int]:
        width, height = self._screen
        return width * self.pixels_per_point, height * self.pixels_per_point
