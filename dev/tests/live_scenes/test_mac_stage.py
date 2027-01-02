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
    rehearsal,
)
from apollo_dev.llm import http_adapter as llm_http_adapter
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

    def read_elements(self) -> tuple[device_domain.Element, ...]:
        return (_WINDOW,) if self.is_running else ()

    def press(self, shortcut: str) -> None:
        pass

    def paste(self, text: str) -> None:
        pass

    def click(self, point: device_domain.Point) -> None:
        pass

    def drag(self, start: device_domain.Point, end: device_domain.Point) -> None:
        pass

    def screen_size(self) -> tuple[int, int]:
        return 1024, 768

    def start_app(self) -> None:
        self.is_running = True
        self.seen_at_start.append(dict(self.preferences))

    def show_app(self) -> None:
        pass

    def quit_app(self) -> None:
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

    def allow_microphone(self) -> None:
        pass

    def forget_microphone_answer(self) -> None:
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
        stack.is_up = False

    with pytest.raises(fakes_domain.TransportError):
        _play(mac, tmp_path, change_the_vm, stack)

    left = (mac.hums_into, mac.microphone, mac.is_offline)
    assert left == (None, mac_stage.MICROPHONE, False)


def test_should_count_only_news_from_during_the_scene(tmp_path: pathlib.Path) -> None:
    mac = FakeMac({"news.old": "1"})
    counts: list[int] = []

    def get_news(play: mac_stage.MacStage) -> None:
        counts.append(play.new_unread_chats())
        mac.preferences["news.new"] = "2"
        counts.append(play.new_unread_chats())

    _play(mac, tmp_path, get_news)

    assert counts == [0, 1]
