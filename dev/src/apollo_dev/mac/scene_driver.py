from __future__ import annotations

import json
from typing import TYPE_CHECKING

import pydantic

from apollo_dev.device import domain as device_domain
from apollo_dev.live_scenes import domain as scenes_domain
from apollo_dev.mac import domain, keys, tart_guest_adapter

if TYPE_CHECKING:
    import pathlib
    from collections.abc import Mapping

_DRAG_SECONDS = 1.0
_SLOW_DRAG_SECONDS = 2.0
_APOLLO = "io.jeph.apollo.dev"
_QUESTIONS = "com.apple.UserNotificationCenter"
_SAFARI = "com.apple.Safari"
# The Mac images of Cirrus Labs all have this password.
_UNLOCK_KEYS = (*"admin", "return")
_UNLOCK_TRIES = 5
_UNLOCK_SECONDS = 2.0


class _Element(pydantic.BaseModel):
    labels: tuple[str, ...]
    x: int
    y: int


class _Shown(pydantic.BaseModel):
    width: int
    height: int
    elements: tuple[_Element, ...]

    def elements_found(self) -> tuple[device_domain.Element, ...]:
        return tuple(
            device_domain.Element(it.labels, device_domain.Point(it.x, it.y))
            for it in self.elements
        )


_NAMES = pydantic.TypeAdapter(frozenset[str])
_HELD = pydantic.TypeAdapter(tuple[str, ...])
_CHANGE = pydantic.TypeAdapter(scenes_domain.WindowChange)
_FRAME = pydantic.TypeAdapter(scenes_domain.Frame)


class VmSceneDriver:
    """Lets scenes use the app in one VM."""

    def __init__(
        self,
        vm: str,
        guest: domain.Guest,
        scripts: tart_guest_adapter.GuestScripts,
        clock: domain.Clock,
    ) -> None:
        self._vm = vm
        self._clock = clock
        self._app = domain.DEFAULT_APP
        self._guest = guest
        self._scripts = scripts

    def read_elements(self) -> tuple[device_domain.Element, ...]:
        return self._read_screen(_APOLLO).elements_found()

    def read_menu_bar(self) -> tuple[device_domain.Element, ...]:
        return self._read_screen(_APOLLO, "menu-bar").elements_found()

    def screen_size(self) -> tuple[int, int]:
        shown = self._read_screen(_APOLLO)
        return shown.width, shown.height

    def work_area(self) -> scenes_domain.Frame:
        return _FRAME.validate_json(self._run("use_screen.swift", "work-area"))

    def press(self, shortcut: str) -> None:
        self._guest.press(self._vm, keys.parse_chord(shortcut))

    def paste(self, text: str) -> None:
        self._guest.copy_text(self._vm, text)
        self.press("cmd+v")

    def click(self, point: device_domain.Point) -> None:
        at = domain.Point(point.x, point.y)
        self._guest.click(self._vm, domain.Click(at, "left", 1))

    def move_pointer(
        self, start: device_domain.Point, end: device_domain.Point
    ) -> None:
        points = (start.x, start.y, end.x, end.y)
        self._run("use_pointer.js", "move", *map(str, points))

    def drag(self, start: device_domain.Point, end: device_domain.Point) -> None:
        self._guest.drag(
            self._vm,
            domain.Drag(
                domain.Point(start.x, start.y),
                domain.Point(end.x, end.y),
                _DRAG_SECONDS,
            ),
        )

    def drag_until_snapped(
        self, start: device_domain.Point, target: device_domain.Point
    ) -> None:
        points = (start.x, start.y, target.x, target.y)
        self._run(
            "use_pointer.js",
            "snap",
            *map(str, points),
            str(_DRAG_SECONDS),
            self._app.removesuffix(".app"),
        )

    def drag_and_hold(
        self,
        start: device_domain.Point,
        end: device_domain.Point,
        held_seconds: float,
    ) -> None:
        numbers = (start.x, start.y, end.x, end.y, _SLOW_DRAG_SECONDS, held_seconds)
        self._run("use_pointer.js", "drag", *map(str, numbers))

    def start_app(self) -> None:
        self._guest.open_app(self._vm, domain.AppStart(self._app, {}, ()))

    def show_app(self) -> None:
        self._run("show_app.sh", self._app)

    def quit_app(self) -> None:
        self._run("quit_app.sh", self._app)

    def crash_app(self) -> None:
        self._run("quit_app.sh", self._app, "TRAP")

    def write_preferences(self, values: Mapping[str, bool | int | str | None]) -> None:
        self._run("use_preferences.py", "write", self._app, json.dumps(dict(values)))

    def read_screen(self) -> domain.Screen:
        return self._guest.read_screen(self._vm)

    def read_app(self, bundle_id: str) -> tuple[device_domain.Element, ...]:
        return self._read_screen(bundle_id).elements_found()

    def open_page(self, url: str) -> None:
        self._run("open_page.sh", url)

    def fill_screen_with_page(self) -> None:
        self._run("use_screen.swift", "fill", _SAFARI)

    def keeps_display_on(self) -> bool:
        name = self._app.removesuffix(".app")
        return self._run("use_display.sh", "is-kept-on", name).strip() == b"true"

    def held_input(self) -> tuple[str, ...]:
        return _HELD.validate_json(self._run("use_keyboard.swift", "held"))

    def choose_keyboard(self, layout: str) -> None:
        self._run("use_keyboard.swift", "layout", layout)

    def watch_windows(self) -> None:
        self._run("use_screen.swift", "watch", _APOLLO)

    def watched_windows(self) -> tuple[scenes_domain.WindowChange, ...]:
        changes = self._run("use_screen.swift", "watched").splitlines()
        return tuple(_CHANGE.validate_json(change) for change in changes)

    def cover_screen(self) -> None:
        self._run("use_screen.swift", "cover")

    def resize_screen(self) -> None:
        self._run("use_screen.swift", "resize")

    def undo_screen(self) -> None:
        self._run("use_screen.swift", "undo")

    def lock(self) -> None:
        self.press("ctrl+cmd+q")

    def is_locked(self) -> bool:
        return self._run("use_display.sh", "is-locked").strip() == b"true"

    def turn_display_off(self) -> None:
        self._run("use_display.sh", "off")

    def start_screen_saver(self) -> None:
        self._run("use_display.sh", "saver")

    def unlock(self) -> None:
        self._run("use_display.sh", "on")
        for _ in range(_UNLOCK_TRIES):
            if not self.is_locked():
                return
            codes = [keys.parse_chord(key).key_code for key in _UNLOCK_KEYS]
            self._run("press_keys.js", ",".join(map(str, codes)))
            self._clock.sleep(_UNLOCK_SECONDS)
        msg = f"The password did not unlock {self._vm!r}."
        raise domain.MacError(msg)

    def take_permission(self, permission: scenes_domain.Permission) -> None:
        self._run("take_permission.sh", self._app, permission)

    def release_input(self) -> None:
        self._run("use_keyboard.swift", "release")

    def close_apps(self) -> None:
        self._run("close_apps.sh")

    def preference_names(self) -> frozenset[str]:
        return _NAMES.validate_json(self._run("use_preferences.py", "names", self._app))

    def uses_microphone(self) -> bool:
        return self._run("use_microphone.swift", "is-used").strip() == b"true"

    def choose_microphone(self, uid: str) -> None:
        self._run("use_microphone.swift", "choose", uid)

    def hum(self, uid: str) -> None:
        self._run("hum.sh", "start", uid)

    def stop_humming(self) -> None:
        self._run("hum.sh", "stop")

    def set_offline(self, *, is_offline: bool) -> None:
        self._run("use_network.sh", "off" if is_offline else "on")

    def grant_permissions(self) -> None:
        self._guest.grant_permissions(self._vm, self._app)

    def forget_microphone_answer(self) -> None:
        self._run("ask_for_microphone.sh", self._app)

    def read_question(self) -> tuple[device_domain.Element, ...]:
        return self._read_screen(_QUESTIONS).elements_found()

    def screenshot(self, output: pathlib.Path) -> None:
        self._guest.take_picture(self._vm, output)

    def _read_screen(self, bundle_id: str, *what: str) -> _Shown:
        return _Shown.model_validate_json(
            self._run("read_elements.swift", bundle_id, *what)
        )

    def _run(self, script: str, *args: str) -> bytes:
        return self._scripts.run(self._vm, script, *args).stdout
