from __future__ import annotations

import dataclasses
from concurrent import futures
from typing import TYPE_CHECKING

from apollo_dev.device import domain as device_domain
from apollo_dev.live_scenes import (
    app_preferences,
    domain,
    mac_cockpit,
    recording,
    shared_stage,
)
from apollo_dev.mac import domain as mac_domain

if TYPE_CHECKING:
    import pathlib
    from collections.abc import Callable, Mapping

MICROPHONE = "BlackHole2ch_UID"
OTHER_MICROPHONE = "BlackHole16ch_UID"

_KEYBOARD = "com.apple.keylayout.US"

_ASSISTANT_ON = "apollo.assistant.on"
_OPEN_CARD = "shift+alt+space"
_CLOSE_WINDOW = "cmd+w"
_X_FROM_BOTTOM = 100
_LET_GO_SECONDS = 10.0
# Too narrow for the list of chats, whose text a scene could mistake for the chat's.
_WINDOW_FRAME = "150 120 620 600 0 0 1024 738 "
_NEWS_PREFIX = "news."
_APOLLO = "Apollo Dev"
_WINDOWS_ABOVE_APPS = 25
"""The level of macOS's status bar, above which Apollo's windows float."""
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
        """Leave the VM as others expect it, as far as it still answers."""
        mac = self._driver
        problems: list[mac_domain.MacError] = []
        for step in (
            mac.release_input,
            mac.undo_screen,
            mac.unlock,
            lambda: mac.choose_keyboard(_KEYBOARD),
            mac.close_apps,
            mac.stop_humming,
            lambda: mac.choose_microphone(MICROPHONE),
            lambda: mac.set_offline(is_offline=False),
            mac.grant_permissions,
        ):
            try:
                step()
            except mac_domain.MacError as problem:
                problems.append(problem)
        self._voice.reset()
        if problems:
            raise problems[0]

    def pilot(self) -> mac_cockpit.MacCockpit:
        return mac_cockpit.MacCockpit(self)

    def prepare(
        self, preferences: Mapping[str, app_preferences.Value] | None = None
    ) -> None:
        self.tidy_up()
        self.kill_apollo()
        self._hermes.finish_work()
        self._llm.reset()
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

    def open_newest_chat(self) -> None:
        self.open_apollo()
        self.see("New conversation")
        self.press("cmd+t")
        self.see("Pick up where you left off")
        self.press("cmd+1")

    def kill_apollo(self) -> None:
        self._driver.quit_app()

    def crash_apollo(self) -> None:
        self._driver.crash_app()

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

    def screen_size(self) -> tuple[int, int]:
        return self._driver.screen_size()

    def open_page(self, url: str) -> None:
        """Open it as large as the screen allows."""
        self._driver.open_page(url)
        self.wait_until("that Safari opens the page", lambda: bool(self.page.reports()))
        self.fill_screen_with_page()

    def fill_screen_with_page(self) -> None:
        self._driver.fill_screen_with_page()

    def move_pointer(
        self, start: device_domain.Point, end: device_domain.Point
    ) -> None:
        self._driver.move_pointer(start, end)

    def while_dragging(
        self,
        start: device_domain.Point,
        end: device_domain.Point,
        held_seconds: float,
        act: Callable[[], None],
    ) -> None:
        """Do something while the user drags, and then holds the button for so long."""
        with futures.ThreadPoolExecutor(max_workers=1) as hand:
            drag = hand.submit(self._driver.drag_and_hold, start, end, held_seconds)
            act()
            drag.result()

    def press(self, shortcut: str) -> None:
        self._driver.press(shortcut)

    def choose_keyboard(self, layout: str) -> None:
        self._driver.choose_keyboard(layout)

    def keeps_display_on(self) -> bool:
        return self._driver.keeps_display_on()

    def held_input(self) -> tuple[str, ...]:
        return self._driver.held_input()

    def see_nothing_held(self) -> None:
        self.wait_until(
            "that every button and key is let go",
            lambda: not self._driver.held_input(),
            _LET_GO_SECONDS,
        )

    def see_in_front(self, app: str) -> None:
        self.wait_until(
            f"{app} in front", lambda: self._driver.read_screen().front_app == app
        )

    def has_window_of(self, app: str) -> bool:
        return any(it.app == app for it in self._driver.read_screen().windows)

    def see_in_text_edit(self, words: str) -> None:
        self.wait_until(
            f"{words!r} in TextEdit",
            lambda: any(
                words in element.labels
                for element in self._driver.read_app("com.apple.TextEdit")
            ),
        )

    def floating_windows(self) -> tuple[domain.Frame, ...]:
        """Find what Apollo shows over other apps."""
        return self._apollo_windows(lambda layer: layer >= _WINDOWS_ABOVE_APPS)

    def see_apollo(self) -> domain.Frame:
        """Wait for Apollo's own window."""
        self.wait_until("Apollo's own window", lambda: bool(self._own_windows()))
        return self._own_windows()[0]

    def _own_windows(self) -> tuple[domain.Frame, ...]:
        return self._apollo_windows(lambda layer: layer == 0)

    def _apollo_windows(
        self, is_wanted: Callable[[int], bool]
    ) -> tuple[domain.Frame, ...]:
        return tuple(
            domain.Frame(it.x, it.y, it.width, it.height)
            for it in self._driver.read_screen().windows
            if it.app == _APOLLO and is_wanted(it.layer)
        )

    def watch_windows(self) -> None:
        self._driver.watch_windows()

    def shown_since(self, frame: domain.Frame) -> int:
        """Say when the window came that is there now, in the Mac's own time."""
        since = 0
        is_there = False
        for change in self._driver.watched_windows():
            was_there = is_there
            is_there = frame in change.frames
            if is_there and not was_there:
                since = change.at
        self.check(f"a window of Apollo at {frame}", passed=is_there)
        return since

    def cover_screen(self) -> None:
        self._driver.cover_screen()

    def resize_screen(self) -> None:
        self._driver.resize_screen()

    def undo_screen(self) -> None:
        """Take back what hides the screen or changed its size."""
        self._driver.undo_screen()

    def lock(self) -> None:
        self._driver.lock()
        self.wait_until("that the screen is locked", self._driver.is_locked)

    def turn_display_off(self) -> None:
        self._driver.turn_display_off()

    def start_screen_saver(self) -> None:
        self._driver.start_screen_saver()

    def unlock(self) -> None:
        self._driver.unlock()

    def take_permission(self, permission: domain.Permission) -> None:
        self._driver.take_permission(permission)

    def drag_to_the_x(self, bubble: device_domain.Element) -> None:
        area = self._driver.work_area()
        target = device_domain.Point(
            round(area.left + area.width / 2),
            round(area.top + area.height - _X_FROM_BOTTOM),
        )
        self._driver.drag_until_snapped(bubble.center, target)

    def open_menu_bar_menu(self, state: str) -> None:
        """Click the app's icon in the menu bar once it shows this."""
        self._click_in_menu_bar(state)

    def choose_in_menu_bar(self, entry: str) -> None:
        self._click_in_menu_bar(entry)

    def see_no_call_in_menu_bar(self, state: str) -> None:
        self.wait_until(
            f"no {state!r} in the menu bar", lambda: not self._in_menu_bar(state)
        )

    def see_microphone_used(self) -> None:
        self.wait_until("that Apollo records", self._driver.uses_microphone)

    def see_microphone_free(self) -> None:
        self.wait_until(
            "that nothing uses the microphone",
            lambda: not self._driver.uses_microphone(),
        )

    def _click_in_menu_bar(self, label: str) -> None:
        self.wait_until(
            f"{label!r} in the menu bar", lambda: bool(self._in_menu_bar(label))
        )
        self.touch(self._in_menu_bar(label)[0].center)

    def _in_menu_bar(self, label: str) -> tuple[device_domain.Element, ...]:
        return device_domain.find_by_label(self._driver.read_menu_bar(), label)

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
