from __future__ import annotations

import abc
import itertools
from typing import TYPE_CHECKING, Self

from apollo_dev.device import domain as device_domain
from apollo_dev.live_scenes import domain, orders, shared_stage
from apollo_dev.skydive import domain as skydive_domain

if TYPE_CHECKING:
    from collections.abc import Callable, Sequence

    from apollo_dev.live_scenes import practice_page

type Spot = tuple[float, float]

DONE = "succeeded"
MOVED = ("move", DONE)
CLICKED = ("click", DONE)

_EMPTY_SPOT = (0.9, 0.35)
_ANSWER_SECONDS = 30.0
_NEAR = 4.0


def is_near(one: float, other: float) -> bool:
    return abs(one - other) <= _NEAR


def follows_zigzag(path: Sequence[Spot], turns: Sequence[Spot]) -> bool:
    """Safari may coalesce moves. Require three quarters of the turns in order."""
    next_turn = 0
    seen = 0
    for x, y in path:
        while next_turn < len(turns) and x > turns[next_turn][0] + _NEAR:
            next_turn += 1
        if next_turn == len(turns):
            break
        across, down = turns[next_turn]
        if is_near(x, across) and is_near(y, down):
            seen += 1
            next_turn += 1
    return seen * 4 >= len(turns) * 3


class Cockpit(abc.ABC):
    """Pilot on a page that tells what he did to it."""

    command_key: str
    """What Skydive holds for shortcuts such as the one that selects everything."""

    device: str
    """What Apollo calls it."""

    pixels_per_point = 1
    """A screenshot has more of them than places to touch on a Retina display."""

    def __init__(self, play: shared_stage.SharedStage) -> None:
        self._play = play
        self._boxes: dict[str, tuple[float, float, float, float]] = {}
        self._scale = 1.0
        """Points for each pixel of the page."""
        self._origin: Spot = (0.0, 0.0)
        self._screen = play.screen_size()

    def open_page(self) -> Self:
        """Open the page, and touch it once to learn where it is on the screen."""
        self._play.page.forget()
        self._open_browser()
        self.wait_for_report("opened")
        self._find_page()
        return self

    def _find_page(self) -> None:
        play = self._play
        width, height = self._screen
        touched = device_domain.Point(
            round(width * _EMPTY_SPOT[0]), round(height * _EMPTY_SPOT[1])
        )

        def is_felt() -> bool:
            # A browser opens the page before it has its place and gets touches.
            play.pause(2 * shared_stage.BRIEF_SECONDS)
            play.touch(touched)
            play.pause(shared_stage.BRIEF_SECONDS)
            return bool(self.reports("down"))

        play.wait_until("that the page feels a touch", is_felt)
        down = self.reports("down")[-1]
        self._boxes = {name: tuple(box) for name, box in down["boxes"].items()}
        self._scale = float(down["scale"]) / self.pixels_per_point
        self._origin = (
            touched.x - down["x"] * self._scale,
            touched.y - down["y"] * self._scale,
        )

    def start(self, *steps: orders.Step) -> None:
        """Let Pilot carry out these steps on the page."""
        self.start_with(orders.CUE, orders.PICTURE, *steps)
        self.cue()

    def start_with(self, *steps: orders.Step) -> None:
        """Let Pilot carry out these steps as soon as he is on."""
        self._start_by(self._start_pilot, *steps)

    def _start_by(self, start_pilot: Callable[[], None], *steps: orders.Step) -> None:
        play = self._play
        play.skydive.queue_scripts(({"steps": steps},))
        earlier = len(play.skydive.sessions())
        start_pilot()
        play.wait_until(
            "that Pilot sees the screen",
            lambda: (
                len(play.skydive.sessions()) > earlier
                and self.session().pictures.count > 0
            ),
        )
        self._see_card_closed()
        promised = self.session().pictures.promised
        play.check(
            f"a picture of {self._picture_size()}, not {promised}",
            passed=(promised.width, promised.height) == self._picture_size(),
        )

    @abc.abstractmethod
    def is_on(self) -> bool:
        """Tell whether the screen says so."""

    @abc.abstractmethod
    def stop(self) -> None: ...

    @abc.abstractmethod
    def asks(self) -> bool:
        """Tell whether a question of Skydive is on the screen."""

    @abc.abstractmethod
    def answer(self, *, may_go_on: bool) -> None: ...

    @abc.abstractmethod
    def _open_browser(self) -> None: ...

    @abc.abstractmethod
    def _start_pilot(self) -> None: ...

    @abc.abstractmethod
    def _see_card_closed(self) -> None: ...

    @abc.abstractmethod
    def _see_nothing_left(self) -> None: ...

    def spot(self, name: str, across: float = 0.5, down: float = 0.5) -> orders.Spot:
        """Find a part of something on the page, as Skydive sees it in its picture."""
        return self.in_picture(self.point(name, across, down))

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

    def pixel(
        self, name: str, across: float = 0.5, down: float = 0.5
    ) -> device_domain.Point:
        """Find a part of something on the page in a screenshot."""
        point = self.point(name, across, down)
        return device_domain.Point(
            point.x * self.pixels_per_point, point.y * self.pixels_per_point
        )

    def pixels(self, picture_pixels: int) -> float:
        """Say how long this is in a screenshot."""
        return self._points(picture_pixels) * self.pixels_per_point

    def page_pixels(self, picture_pixels: int) -> float:
        """Say how much of the page is as long as this in Skydive's picture."""
        return self._points(picture_pixels) / self._scale

    def _points(self, picture_pixels: int) -> float:
        return picture_pixels * max(self._screen) / max(self._picture_size())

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

    def wait_for_drag(self, start: Spot, end: Spot) -> practice_page.Report:
        return self.wait_for_report(
            "dragged",
            lambda it: all(map(is_near, (*it["from"], *it["to"]), (*start, *end))),
        )

    def ask_first(
        self, seconds: int, *after: orders.Step, action: str = "send message"
    ) -> None:
        """Let Skydive ask the user before he clicks the first button."""
        what = orders.confirm(self.spot("first"), seconds, action)
        self.start(orders.order(what), *after)
        self.see_question()

    def see_question(self) -> None:
        self._play.wait_until("the card that asks", self.asks)
        self._play.pause(shared_stage.BRIEF_SECONDS)

    def see_no_question(self) -> None:
        self._play.wait_until(
            "that the card that asks is gone", lambda: not self.asks()
        )

    def see_it_over(self, ended_by: str) -> None:
        """Wait until Pilot has ended and nothing of him is left on the screen."""
        play = self._play
        play.wait_until("that Pilot's bar is gone", lambda: not self.is_on())
        self._see_nothing_left()
        play.wait_until(
            "that Skydive's session has ended", lambda: self.session().state == "ended"
        )
        ended = self.session().ended_by
        play.check(f"an end by {ended_by}, not {ended}", passed=ended == ended_by)

    @abc.abstractmethod
    def _picture_size(self) -> tuple[int, int]: ...

    def in_picture(self, point: device_domain.Point) -> orders.Spot:
        """Say where Skydive sees this point of the screen."""
        width, height = self._screen
        picture_width, picture_height = self._picture_size()
        return point.x * picture_width // width, point.y * picture_height // height
