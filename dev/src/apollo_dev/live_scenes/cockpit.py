from __future__ import annotations

import itertools
from typing import TYPE_CHECKING

from apollo_dev.device import domain as device_domain
from apollo_dev.live_scenes import domain, orders, shared_stage, stage
from apollo_dev.skydive import domain as skydive_domain

if TYPE_CHECKING:
    from collections.abc import Callable

    from apollo_dev.live_scenes import practice_page

type Spot = tuple[float, float]

_CHROME = "com.android.chrome"
_CHROME_FLAGS = "chrome --disable-fre --no-default-browser-check --no-first-run"
_CHROME_FLAGS_FILE = "/data/local/tmp/chrome-command-line"
_LONGEST_PICTURE_EDGE = 1568
_EMPTY_SPOT = (0.9, 0.35)
_ASSISTANT_WINDOW = "VoiceInteractionSession"
_PILOT_WINDOW = "Apollo Pilot"
_START_SECONDS = 180.0
_ANSWER_SECONDS = 30.0


class Cockpit:
    """Pilot on a page that tells what he did to it.

    Nothing here may look at the screen with `see` while Pilot is on, because that
    turns mobile control off and ends him.
    """

    def __init__(self, play: stage.Stage) -> None:
        self._play = play
        self._boxes: dict[str, tuple[float, float, float, float]] = {}
        self._scale = 1.0
        self._origin: Spot = (0.0, 0.0)
        self._screen = play.screen_size()

    def open_page(self) -> None:
        """Open the page, and touch it once to learn where it is on the screen."""
        play = self._play
        play.allow_android_control()
        play.shell(f"echo '{_CHROME_FLAGS}' > {_CHROME_FLAGS_FILE}")
        play.shell(f"am set-debug-app --persistent {_CHROME}")
        play.shell(f"am force-stop {_CHROME}")
        # Otherwise it covers the page with a question about them.
        play.shell(f"pm grant {_CHROME} android.permission.POST_NOTIFICATIONS")
        play.page.forget()
        play.shell(
            f"am start -W -a android.intent.action.VIEW -d {play.page.url} {_CHROME}"
        )
        self.wait_for_report("opened")
        width, height = self._screen
        touched = device_domain.Point(
            round(width * _EMPTY_SPOT[0]), round(height * _EMPTY_SPOT[1])
        )

        def is_felt() -> bool:
            # Chrome opens the page before it has its place and gets touches.
            play.pause(2 * shared_stage.BRIEF_SECONDS)
            play.touch(touched)
            play.pause(shared_stage.BRIEF_SECONDS)
            return bool(self.reports("down"))

        play.wait_until("that the page feels a touch", is_felt)
        down = self.reports("down")[-1]
        self._boxes = {name: tuple(box) for name, box in down["boxes"].items()}
        self._scale = float(down["scale"])
        self._origin = (
            touched.x - down["x"] * self._scale,
            touched.y - down["y"] * self._scale,
        )

    def start(self, *steps: orders.Step) -> None:
        """Let Pilot carry out these steps on the page."""
        play = self._play
        play.skydive.queue_scripts(({"steps": [orders.CUE, orders.PICTURE, *steps]},))
        # Answers Android's question about sharing the screen, which can't be read.
        play.shell(f"appops set {stage.APP} PROJECT_MEDIA allow")
        play.hold_power()
        button = play.see("Start Pilot", _START_SECONDS).center
        play.see_android_control()
        play.page.forget()
        play.touch(button)
        play.wait_until(
            "that Pilot sees the screen",
            lambda: bool(play.skydive.sessions()) and self.session().pictures.count > 0,
        )
        play.wait_until(
            "that the card has closed", lambda: not play.shows_window(_ASSISTANT_WINDOW)
        )
        promised = self.session().pictures.promised
        play.check(
            f"a picture of {self._picture_size()}, not {promised}",
            passed=(promised.width, promised.height) == self._picture_size(),
        )
        self.cue()

    def spot(self, name: str, across: float = 0.5, down: float = 0.5) -> orders.Spot:
        """Find a part of something on the page, as Skydive sees it in its picture."""
        return self._in_picture(self.point(name, across, down))

    def point(
        self, name: str, across: float = 0.5, down: float = 0.5
    ) -> device_domain.Point:
        x, y = self.on_page(name, across, down)
        return device_domain.Point(
            round(self._origin[0] + x * self._scale),
            round(self._origin[1] + y * self._scale),
        )

    def on_page(self, name: str, across: float = 0.5, down: float = 0.5) -> Spot:
        x, y, width, height = self._boxes[name]
        return x + width * across, y + height * down

    def page_pixels(self, picture_pixels: int) -> float:
        """Say how much of the page is as long as this in Skydive's picture."""
        return self.screen_pixels(picture_pixels) / self._scale

    def screen_pixels(self, picture_pixels: int) -> float:
        return picture_pixels * self._screen[1] / _LONGEST_PICTURE_EDGE

    def cue(self) -> None:
        self._play.skydive.cue()

    def session(self) -> skydive_domain.Session:
        return skydive_domain.choose_session(self._play.skydive.sessions())

    def results(self) -> list[tuple[str, str]]:
        """Return each command with its status, and the code if it wasn't done."""
        return [
            (
                str(command.command["type"]).removeprefix("computer."),
                " ".join(filter(None, (command.status, command.code))) or "no result",
            )
            for command in self.session().commands
        ]

    def see_results(self, *expected: tuple[str, str]) -> None:
        """Wait for exactly these results, in the order of the commands."""
        try:
            self._play.wait_until(
                "the results",
                lambda: self.results() == list(expected),
                _ANSWER_SECONDS,
            )
        except domain.SceneFailedError as error:
            msg = f"Expected the results {list(expected)}, not {self.results()}."
            raise domain.SceneFailedError(msg) from error
        refusals = [
            entry.message["error"]
            for entry in self.session().sent
            if entry.message.get("type") == "error"
        ]
        self._play.check(
            f"nothing that Skydive refuses to hear, not {refusals}",
            passed=not refusals,
        )

    def held_keys(self) -> list[object]:
        """Return the keys that Apollo said were held, each time that changed."""
        told = [
            entry.message["held_modifiers"]
            for entry in self.session().received
            if "held_modifiers" in entry.message
        ]
        return [keys for keys, _ in itertools.groupby(told)]

    def texts(self) -> list[str]:
        """Return what Apollo told Skydive in words."""
        return [
            text
            for entry in self.session().received
            if isinstance(text := entry.message.get("text"), str)
        ]

    def reports(self, what: str) -> list[practice_page.Report]:
        return [it for it in self._play.page.reports() if it["what"] == what]

    def wait_for_report(
        self,
        what: str,
        is_right: Callable[[practice_page.Report], bool] = lambda _: True,
    ) -> practice_page.Report:
        def found() -> list[practice_page.Report]:
            return [it for it in self.reports(what) if is_right(it)]

        try:
            self._play.wait_until(
                f"that the page reports {what!r}", lambda: any(found())
            )
        except domain.SceneFailedError as error:
            msg = f"{error} It reported {self._play.page.reports()}."
            raise domain.SceneFailedError(msg) from error
        return found()[0]

    def see_clicks(self, *names: str) -> None:
        """Expect these clicks on the page since Pilot started, and no others."""
        self._play.pause(shared_stage.BRIEF_SECONDS)
        clicks = [str(report["on"]) for report in self.reports("click")]
        self._play.check(
            f"clicks on {list(names)}, not {clicks}", passed=clicks == list(names)
        )

    def card(self) -> tuple[int, int, int, int] | None:
        """Find the card that asks the user, beside the ink that covers the screen."""
        cards = [
            frame
            for frame in self._play.windows_called(_PILOT_WINDOW)
            if 0 < frame[3] - frame[1] < self._screen[1] // 2
        ]
        return cards[0] if cards else None

    def see_card(self) -> None:
        self._play.wait_until("the card that asks", lambda: self.card() is not None)
        self._play.pause(shared_stage.BRIEF_SECONDS)

    def see_no_card(self) -> None:
        self._play.wait_until(
            "that the card that asks is gone", lambda: self.card() is None
        )

    def touch_card(self, from_right: int, from_bottom: int) -> None:
        """Touch the card this many dp from its corner."""
        card = self.card()
        if card is None:
            msg = "Expected the card that asks."
            raise domain.SceneFailedError(msg)
        self._play.touch(
            device_domain.Point(
                round(card[2] - from_right * self._scale),
                round(card[3] - from_bottom * self._scale),
            )
        )

    def see_it_over(self, ended_by: str) -> None:
        """Wait until Pilot has ended and nothing of him is left on the screen."""
        play = self._play
        play.wait_until("that Pilot's bar is gone", lambda: play.control_bar() is None)
        play.wait_until(
            "that Pilot's ink and card are gone",
            lambda: not play.windows_called(_PILOT_WINDOW),
        )
        play.wait_until(
            "that Skydive's session has ended", lambda: self.session().state == "ended"
        )
        ended = self.session().ended_by
        play.check(f"an end by {ended_by}, not {ended}", passed=ended == ended_by)

    def _picture_size(self) -> tuple[int, int]:
        width, height = self._screen
        longest = max(width, height)
        edges = (edge * _LONGEST_PICTURE_EDGE // longest for edge in (width, height))
        fitted_width, fitted_height = (edge // 2 * 2 for edge in edges)
        return fitted_width, fitted_height

    def _in_picture(self, point: device_domain.Point) -> orders.Spot:
        width, height = self._screen
        picture_width, picture_height = self._picture_size()
        return point.x * picture_width // width, point.y * picture_height // height
