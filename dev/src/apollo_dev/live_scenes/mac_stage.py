from __future__ import annotations

import dataclasses
from typing import TYPE_CHECKING

from apollo_dev.device import domain as device_domain
from apollo_dev.live_scenes import app_preferences, recording, shared_stage

if TYPE_CHECKING:
    import pathlib
    from collections.abc import Mapping

    from apollo_dev.live_scenes import domain

MICROPHONE = "BlackHole2ch_UID"
OTHER_MICROPHONE = "BlackHole16ch_UID"

_ASSISTANT_ON = "apollo.assistant.on"
_OPEN_CARD = "shift+alt+space"
_CLOSE_WINDOW = "cmd+w"
_X_HEIGHT = 0.907
# Too narrow for the list of chats, whose text a scene could mistake for the chat's.
_WINDOW_FRAME = "150 120 620 600 0 0 1024 738 "
_NEWS_PREFIX = "news."
_USUAL_PREFERENCES: Mapping[str, app_preferences.Value | None] = {
    _ASSISTANT_ON: True,
    app_preferences.OPENS_IN_LIVE: False,
    app_preferences.QUIET_MINUTES: 2,
    app_preferences.INTRODUCED: True,
    app_preferences.AGENT_NAME: None,
    app_preferences.LAST_VIEW: None,
    "NSWindow Frame Apollo": _WINDOW_FRAME,
}


@dataclasses.dataclass(frozen=True)
class Ports(shared_stage.Ports):
    driver: domain.MacDriver


class MacStage(shared_stage.SharedStage):
    """Everything a scene can do to a Mac in a VM, and see there."""

    def __init__(self, ports: Ports, name: str, folder: pathlib.Path) -> None:
        super().__init__(ports, name, folder)
        self._driver = ports.driver

    def tidy_up(self) -> None:
        # The VM comes first, as others use it, even if the stack no longer answers.
        self._driver.stop_humming()
        self._driver.choose_microphone(MICROPHONE)
        self.set_offline(is_offline=False)
        self._voice.reset()

    def prepare(
        self, preferences: Mapping[str, app_preferences.Value] | None = None
    ) -> None:
        self.tidy_up()
        self.kill_apollo()
        self._hermes.finish_work()
        self._llm.reset()
        self._driver.allow_microphone()
        self._driver.write_preferences({**_USUAL_PREFERENCES, **(preferences or {})})
        self._old_news = self._news()
        self._start_apollo()

    def set_preference(self, name: str, *, value: app_preferences.Value) -> None:
        # A running app would write its old settings back.
        self.kill_apollo()
        self._driver.write_preferences({name: value})

    def choose_microphone(self, uid: str) -> None:
        self._driver.choose_microphone(uid)

    def hum(self, uid: str = MICROPHONE) -> None:
        """Play a tone into one microphone until the scene is over."""
        self._driver.hum(uid)

    def recorded_seconds(self) -> float:
        return self.call().audio.seconds

    def loudest_since(self, seconds: float) -> float:
        """Say how loud the app's microphone got after this second of the call."""
        return recording.loudest_since(self._voice.audio(self.call().id), seconds)

    def open_apollo(self) -> None:
        self._driver.show_app()

    def kill_apollo(self) -> None:
        self._driver.quit_app()

    def restart_apollo(self) -> None:
        self.kill_apollo()
        self._start_apollo()

    def call_assistant(self) -> None:
        self._driver.press(_OPEN_CARD)

    def go_home(self) -> None:
        self._driver.press(_CLOSE_WINDOW)
        self.pause(2 * shared_stage.BRIEF_SECONDS)

    def set_offline(self, *, is_offline: bool) -> None:
        self._driver.set_offline(is_offline=is_offline)

    def set_introduced(self, *, value: bool) -> None:
        self.set_preference(app_preferences.INTRODUCED, value=value)

    def forbid_microphone(self) -> None:
        self._driver.forget_microphone_answer()

    def allow_microphone_when_asked(self, picture: str) -> None:
        self._answer_question("Allow", picture)

    def refuse_microphone_when_asked(self, picture: str) -> None:
        self._answer_question("Don\u2019t Allow", picture)

    def type_in_card(self, text: str) -> None:
        self._driver.paste(text)
        self._driver.press("return")

    def touch(self, point: device_domain.Point) -> None:
        self._driver.click(point)

    def drag_to(
        self, bubble: device_domain.Element, target: device_domain.Point
    ) -> None:
        self._driver.drag(bubble.center, target)

    def drag_to_the_x(self, bubble: device_domain.Element) -> None:
        width, height = self._driver.screen_size()
        x = device_domain.Point(width // 2, round(height * _X_HEIGHT))
        self._driver.drag(bubble.center, x)

    def see_microphone_used(self) -> None:
        self.wait_until("that Apollo records", self._driver.uses_microphone)

    def see_microphone_free(self) -> None:
        self.wait_until(
            "that nothing uses the microphone",
            lambda: not self._driver.uses_microphone(),
        )

    def _start_apollo(self) -> None:
        self._driver.start_app()
        self.wait_until("Apollo's window", lambda: bool(self._windows()))
        self.pause(2 * shared_stage.BRIEF_SECONDS)
        self.go_home()

    def _answer_question(self, answer: str, picture: str) -> None:
        buttons: list[device_domain.Element] = []

        def is_asked() -> bool:
            asked = self._driver.read_question()
            buttons[:] = [it for it in asked if answer in it.labels]
            return bool(buttons)

        self.wait_until("that macOS asks about the microphone", is_asked)
        self.shoot(picture)
        self.touch(buttons[0].center)

    def _windows(self) -> tuple[device_domain.Element, ...]:
        return self._driver.read_elements()

    def _save_picture(self, path: pathlib.Path) -> None:
        self._driver.screenshot(path)

    def _news(self) -> frozenset[str]:
        names = self._driver.preference_names()
        return frozenset(name for name in names if name.startswith(_NEWS_PREFIX))
