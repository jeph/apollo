from __future__ import annotations

import collections
import dataclasses
from typing import TYPE_CHECKING

import httpx

from apollo_dev.device import domain as device_domain
from apollo_dev.live_scenes import domain, practice_page, rehearsal, stage
from apollo_dev.llm import http_adapter as llm_http_adapter
from apollo_dev.skydive import http_adapter as skydive_http_adapter
from apollo_dev.voice import http_adapter as voice_http_adapter

if TYPE_CHECKING:
    import pathlib
    from collections.abc import Callable

_SERIAL = "emulator-5558"


class FakeClock:
    def __init__(self) -> None:
        self._seconds = 0.0

    def now(self) -> float:
        return self._seconds

    def sleep(self, seconds: float) -> None:
        self._seconds += seconds


class FakeDriver:
    """Shows one screen after the other, and the last one from then on.

    None stands for a screen that can't be read.
    """

    def __init__(self, *screens: tuple[device_domain.Element, ...] | None) -> None:
        self._screens = collections.deque(screens or ((),))
        self.console_lines: list[str] = []

    def read_windows(self, serial: str) -> tuple[device_domain.Element, ...]:
        assert serial == _SERIAL
        screen = self._screens[0]
        if len(self._screens) > 1:
            self._screens.popleft()
        if screen is None:
            msg = "uiautomator gave nothing"
            raise device_domain.ScreenUnreadableError(msg)
        return screen

    def shell(self, serial: str, command: str) -> str:
        assert serial == _SERIAL
        is_about_assistant = command == "dumpsys voiceinteraction"
        return "mBound=true mService=android" if is_about_assistant else ""

    def console(self, serial: str, command: str) -> None:
        assert serial == _SERIAL
        self.console_lines.append(command)

    def screenshot(self, serial: str, output: pathlib.Path) -> None:
        assert serial == _SERIAL
        output.write_bytes(b"png")


def _answer(request: httpx.Request) -> httpx.Response:
    answers: dict[str, dict[str, object]] = {
        "/_control/reset": {"status": "reset"},
        "/_control/skydive/sessions": {"sessions": []},
    }
    return httpx.Response(200, json=answers.get(request.url.path, {"calls": []}))


class FakeHermes:
    def finish_work(self) -> None:
        pass


@dataclasses.dataclass
class Theatre:
    folder: pathlib.Path
    driver: FakeDriver
    answer: Callable[[httpx.Request], httpx.Response] = _answer
    results: list[domain.Result] = dataclasses.field(default_factory=list)

    def play(self, *scenes: domain.Scene[stage.Stage] | domain.OpenScene) -> None:
        http = httpx.Client(transport=httpx.MockTransport(self.answer))
        ports = stage.Ports(
            driver=self.driver,
            voice=voice_http_adapter.HttpFakeVoiceClient("http://voice", http),
            skydive=skydive_http_adapter.HttpFakeSkydiveClient("http://voice", http),
            page=practice_page.PracticePage(),
            llm=llm_http_adapter.HttpFakeLlmClient("http://llm", http),
            hermes=FakeHermes(),
            clock=FakeClock(),
        )
        rehearsal.Rehearsal(
            lambda name: stage.Stage(_SERIAL, ports, name, self.folder),
            ports.clock,
            lambda: 4.0,
            self.folder,
            self.results.append,
        ).play(scenes)


def _element(label: str, x: int, y: int) -> device_domain.Element:
    return device_domain.Element((label,), device_domain.Point(x, y))


def _scene(name: str, play: Callable[[stage.Stage], None]) -> domain.Scene[stage.Stage]:
    return domain.Scene(name, ("something",), play)


def test_should_go_on_after_a_failed_scene_and_keep_what_it_showed(
    tmp_path: pathlib.Path,
) -> None:
    theatre = Theatre(tmp_path, FakeDriver((_element("Try again", 10, 20),)))

    theatre.play(
        _scene("breaks", lambda play: play.must_not_see("Try again")),
        _scene("works", lambda play: play.shoot("done")),
        domain.OpenScene("waits", ("something",), "Waits for T30"),
    )

    assert theatre.results == [
        domain.Result(
            "breaks",
            "failed",
            "Expected no 'Try again' on the screen.",
            2.0,
            4.0,
            ("breaks-1-failed.png",),
        ),
        domain.Result("works", "passed", "", 2.0, 4.0, ("works-1-done.png",)),
        domain.Result("waits", "not scripted", "Waits for T30"),
    ]
    assert (
        tmp_path / "breaks.txt"
    ).read_text() == "'Try again'\nThe fake voice has no calls yet.\n"


def test_should_go_on_after_a_scene_whose_script_the_fake_voice_rejects(
    tmp_path: pathlib.Path,
) -> None:
    def reject_scripts(request: httpx.Request) -> httpx.Response:
        if request.url.path == "/_control/queue":
            return httpx.Response(400, json={"error": {"message": "Unknown 'stepz'."}})
        return _answer(request)

    theatre = Theatre(tmp_path, FakeDriver(), reject_scripts)

    theatre.play(
        _scene("breaks", lambda play: play.script_voice(stepz=[])),
        _scene("works", lambda play: play.shoot("done")),
    )

    assert theatre.results == [
        domain.Result(
            "breaks",
            "failed",
            "fake-voice POST /_control/queue returned HTTP 400: Unknown 'stepz'.",
            2.0,
            4.0,
            ("breaks-1-failed.png",),
        ),
        domain.Result("works", "passed", "", 2.0, 4.0, ("works-1-done.png",)),
    ]


def test_should_not_take_an_unreadable_screen_for_an_empty_one(
    tmp_path: pathlib.Path,
) -> None:
    theatre = Theatre(tmp_path, FakeDriver(None, (_element("Try again", 10, 20),)))

    theatre.play(_scene("breaks", lambda play: play.must_not_see("Try again")))

    assert [result.reason for result in theatre.results] == [
        "Expected no 'Try again' on the screen."
    ]


def test_should_tap_a_label_only_once_it_stands_still(tmp_path: pathlib.Path) -> None:
    driver = FakeDriver(
        (),
        (_element("Talk live", 50, 300),),
        (_element("Talk live", 50, 200),),
        (_element("Talk live", 50, 200),),
    )
    theatre = Theatre(tmp_path, driver)

    theatre.play(_scene("taps", lambda play: play.tap("Talk live")))

    assert [line for line in driver.console_lines if "mouse" in line] == [
        "event mouse 50 200 0 1",
        "event mouse 50 200 0 0",
    ]
