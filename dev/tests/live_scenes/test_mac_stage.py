from __future__ import annotations

import dataclasses
from typing import TYPE_CHECKING

import httpx
import pytest

from apollo_dev.device import domain as device_domain
from apollo_dev.fakes import domain as fakes_domain
from apollo_dev.live_scenes import (
    app_preferences,
    domain,
    mac_stage,
    practice_page,
    rehearsal,
)
from apollo_dev.llm import http_adapter as llm_http_adapter
from apollo_dev.mac import domain as mac_domain
from apollo_dev.skydive import http_adapter as skydive_http_adapter
from apollo_dev.voice import http_adapter as voice_http_adapter

if TYPE_CHECKING:
    import pathlib
    from collections.abc import Callable, Mapping

_WINDOW = device_domain.Element(("Apollo Dev",), device_domain.Point(5, 5))


class FakeClock:
    def __init__(self) -> None:
        self._seconds = 0.0

    def now(self) -> float:
        return self._seconds

    def sleep(self, seconds: float) -> None:
        self._seconds += seconds


class FakeBrowser:
    """Shows the practice page below its own bar, at half size."""

    _TOP = 80
    _SCALE = 0.5

    def __init__(self, page: practice_page.PracticePage) -> None:
        self._reports = f"http://127.0.0.1:{page.port}/reports"

    def open(self, url: str) -> None:
        httpx.post(self._reports, json={"what": "opened", "path": url})

    def click(self, point: device_domain.Point) -> None:
        down = {
            "what": "down",
            "x": point.x / self._SCALE,
            "y": (point.y - self._TOP) / self._SCALE,
            "scale": self._SCALE * 2,
            "boxes": {"first": [100, 200, 40, 20]},
        }
        httpx.post(self._reports, json=down)


@dataclasses.dataclass
class FakeMac:
    """A Mac that keeps preferences like macOS: a running app would undo changes."""

    preferences: dict[str, app_preferences.Value] = dataclasses.field(
        default_factory=dict
    )
    is_running: bool = True
    hums_into: str | None = None
    is_offline: bool = False
    microphone: str = mac_stage.OTHER_MICROPHONE
    seen_at_start: list[dict[str, app_preferences.Value]] = dataclasses.field(
        default_factory=list
    )
    held: tuple[str, ...] = ()
    window_changes: tuple[domain.WindowChange, ...] = ()
    browser: FakeBrowser | None = None
    taken: domain.Permission | None = None
    has_other_password: bool = False
    drop: tuple[device_domain.Point, device_domain.Point] | None = None

    def read_elements(self) -> tuple[device_domain.Element, ...]:
        return (_WINDOW,) if self.is_running else ()

    def read_menu_bar(self) -> tuple[device_domain.Element, ...]:
        return ()

    def press(self, shortcut: str) -> None:
        pass

    def paste(self, text: str) -> None:
        pass

    def click(self, point: device_domain.Point) -> None:
        if self.browser is not None:
            self.browser.click(point)

    def move_pointer(
        self, start: device_domain.Point, end: device_domain.Point
    ) -> None:
        pass

    def drag(self, start: device_domain.Point, end: device_domain.Point) -> None:
        pass

    def drag_until_snapped(
        self, start: device_domain.Point, target: device_domain.Point
    ) -> None:
        self.drop = start, target

    def drag_and_hold(
        self,
        start: device_domain.Point,
        end: device_domain.Point,
        held_seconds: float,
    ) -> None:
        pass

    def screen_size(self) -> tuple[int, int]:
        return 1024, 768

    def work_area(self) -> domain.Frame:
        return domain.Frame(0, 30, 1024, 669)

    def start_app(self) -> None:
        self.is_running = True
        self.seen_at_start.append(dict(self.preferences))

    def show_app(self) -> None:
        pass

    def quit_app(self) -> None:
        self.is_running = False

    def crash_app(self) -> None:
        self.is_running = False

    def write_preferences(
        self, values: Mapping[str, app_preferences.Value | None]
    ) -> None:
        assert not self.is_running
        for name, value in values.items():
            self.preferences.pop(name, None)
            if value is not None:
                self.preferences[name] = value

    def preference_names(self) -> frozenset[str]:
        return frozenset(self.preferences)

    def uses_microphone(self) -> bool:
        return False

    def choose_microphone(self, uid: str) -> None:
        self.microphone = uid

    def hum(self, uid: str) -> None:
        self.hums_into = uid

    def stop_humming(self) -> None:
        self.hums_into = None

    def set_offline(self, *, is_offline: bool) -> None:
        self.is_offline = is_offline

    def grant_permissions(self) -> None:
        self.taken = None

    def forget_microphone_answer(self) -> None:
        pass

    def read_screen(self) -> mac_domain.Screen:
        return mac_domain.Screen(None, ())

    def read_app(self, bundle_id: str) -> tuple[device_domain.Element, ...]:
        del bundle_id
        return ()

    def open_page(self, url: str) -> None:
        assert self.browser is not None
        self.browser.open(url)

    def fill_screen_with_page(self) -> None:
        pass

    def keeps_display_on(self) -> bool:
        return False

    def held_input(self) -> tuple[str, ...]:
        return self.held

    def choose_keyboard(self, layout: str) -> None:
        pass

    def watch_windows(self) -> None:
        pass

    def watched_windows(self) -> tuple[domain.WindowChange, ...]:
        return self.window_changes

    def cover_screen(self) -> None:
        pass

    def resize_screen(self) -> None:
        pass

    def undo_screen(self) -> None:
        pass

    def lock(self) -> None:
        pass

    def is_locked(self) -> bool:
        return False

    def turn_display_off(self) -> None:
        pass

    def start_screen_saver(self) -> None:
        pass

    def unlock(self) -> None:
        if self.has_other_password:
            msg = "The password is wrong."
            raise mac_domain.MacError(msg)

    def take_permission(self, permission: domain.Permission) -> None:
        self.taken = permission

    def release_input(self) -> None:
        self.held = ()

    def close_apps(self) -> None:
        pass

    def read_question(self) -> tuple[device_domain.Element, ...]:
        return ()

    def screenshot(self, output: pathlib.Path) -> None:
        output.write_bytes(b"png")


class FakeHermes:
    def finish_work(self) -> None:
        pass


@dataclasses.dataclass
class FakeStack:
    is_up: bool = True


def _play(
    mac: FakeMac,
    folder: pathlib.Path,
    play: Callable[[mac_stage.MacStage], None],
    stack: FakeStack | None = None,
    page: practice_page.PracticePage | None = None,
) -> list[domain.Result]:
    def answer(request: httpx.Request) -> httpx.Response:
        if stack is not None and not stack.is_up:
            msg = "The stack is down."
            raise httpx.ConnectError(msg)
        is_reset = request.url.path == "/_control/reset"
        return httpx.Response(200, json={"status": "reset"} if is_reset else {})

    http = httpx.Client(transport=httpx.MockTransport(answer))
    ports = mac_stage.Ports(
        driver=mac,
        skydive=skydive_http_adapter.HttpFakeSkydiveClient("http://voice", http),
        page=page or practice_page.PracticePage(),
        voice=voice_http_adapter.HttpFakeVoiceClient("http://voice", http),
        llm=llm_http_adapter.HttpFakeLlmClient("http://llm", http),
        hermes=FakeHermes(),
        clock=FakeClock(),
    )
    results: list[domain.Result] = []
    rehearsal.Rehearsal(
        lambda name: mac_stage.MacStage(ports, name, folder),
        ports.clock,
        lambda: 4.0,
        folder,
        results.append,
    ).play((domain.MacScene("scene", ("something",), play),))
    return results


def test_should_start_each_scene_without_what_an_earlier_one_left(
    tmp_path: pathlib.Path,
) -> None:
    mac = FakeMac({app_preferences.AGENT_NAME: "Old", "another": 1})

    results = _play(mac, tmp_path, lambda _: None)

    assert [result.outcome for result in results] == ["passed"]
    assert mac.seen_at_start == [
        {
            "another": 1,
            "apollo.assistant.on": True,
            app_preferences.OPENS_IN_LIVE: False,
            app_preferences.QUIET_MINUTES: 2,
            app_preferences.INTRODUCED: True,
            "NSWindow Frame Apollo": mac.preferences["NSWindow Frame Apollo"],
        }
    ]


def test_should_leave_the_vm_as_it_was_even_if_the_stack_is_gone(
    tmp_path: pathlib.Path,
) -> None:
    mac = FakeMac()
    stack = FakeStack()

    def change_the_vm(play: mac_stage.MacStage) -> None:
        play.hum()
        play.choose_microphone(mac_stage.OTHER_MICROPHONE)
        play.set_offline(is_offline=True)
        mac.held = ("left button",)
        stack.is_up = False

    with pytest.raises(fakes_domain.TransportError):
        _play(mac, tmp_path, change_the_vm, stack)

    left = (mac.hums_into, mac.microphone, mac.is_offline, mac.held)
    assert left == (None, mac_stage.MICROPHONE, False, ())


def test_should_tidy_up_the_rest_of_the_vm_if_one_part_of_it_fails(
    tmp_path: pathlib.Path,
) -> None:
    mac = FakeMac()

    def change_the_vm(play: mac_stage.MacStage) -> None:
        play.set_offline(is_offline=True)
        play.take_permission("PostEvent")
        mac.has_other_password = True

    with pytest.raises(mac_domain.MacError, match="password"):
        _play(mac, tmp_path, change_the_vm)

    assert (mac.is_offline, mac.taken) == (False, None)


def test_should_drop_pip_on_the_x_above_the_dock(tmp_path: pathlib.Path) -> None:
    mac = FakeMac()
    pip = device_domain.Element(("Apollo",), device_domain.Point(997, 400))

    _play(mac, tmp_path, lambda play: play.drag_to_the_x(pip))

    assert mac.drop == (pip.center, device_domain.Point(512, 599))


def test_should_count_only_news_from_during_the_scene(tmp_path: pathlib.Path) -> None:
    mac = FakeMac({"news.old": "1"})
    counts: list[int] = []

    def get_news(play: mac_stage.MacStage) -> None:
        counts.append(play.new_unread_chats())
        mac.preferences["news.new"] = "2"
        counts.append(play.new_unread_chats())

    _play(mac, tmp_path, get_news)

    assert counts == [0, 1]


def test_should_say_since_when_a_window_is_there(tmp_path: pathlib.Path) -> None:
    banner = domain.Frame(320, -4, 384, 120)
    sheet = domain.Frame(152, 30, 720, 738)
    mac = FakeMac(
        window_changes=(
            domain.WindowChange(100, (banner,)),
            domain.WindowChange(200, (sheet,)),
            domain.WindowChange(300, (sheet, banner)),
            domain.WindowChange(400, (banner,)),
        )
    )
    times: list[int] = []

    _play(mac, tmp_path, lambda play: times.append(play.shown_since(banner)))

    assert times == [300]


def test_should_fail_a_scene_after_which_something_is_still_held(
    tmp_path: pathlib.Path,
) -> None:
    mac = FakeMac()

    def hold(play: mac_stage.MacStage) -> None:
        mac.held = ("shift",)
        play.see_nothing_held()

    [result] = _play(mac, tmp_path, hold)

    assert result.outcome == "failed"


def test_should_find_the_page_in_the_picture_that_skydive_sees(
    tmp_path: pathlib.Path,
) -> None:
    spots: list[object] = []

    with practice_page.PracticePage(
        practice_page.Host("127.0.0.1", "127.0.0.1")
    ) as page:

        def look(play: mac_stage.MacStage) -> None:
            pilot = play.pilot().open_page()
            spots.extend((pilot.point("first"), pilot.pixel("first")))
            spots.append(pilot.spot("first"))
            spots.append(pilot.spot_on(pilot.point("first"), (1024, 640)))

        _play(FakeMac(browser=FakeBrowser(page)), tmp_path, look, page=page)

    assert spots == [
        device_domain.Point(60, 185),
        device_domain.Point(120, 370),
        (120, 370),
        (120, 370 + 128),
    ]
