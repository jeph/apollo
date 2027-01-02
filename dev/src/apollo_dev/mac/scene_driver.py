from __future__ import annotations

import json
from typing import TYPE_CHECKING

import pydantic

from apollo_dev.device import domain as device_domain
from apollo_dev.mac import domain, keys, tart_guest_adapter

if TYPE_CHECKING:
    import pathlib
    from collections.abc import Mapping

_DRAG_SECONDS = 1.0
_APOLLO = "io.jeph.apollo.dev"
_QUESTIONS = "com.apple.UserNotificationCenter"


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


class VmSceneDriver:
    """Lets scenes use the app in one VM."""

    def __init__(
        self, vm: str, guest: domain.Guest, scripts: tart_guest_adapter.GuestScripts
    ) -> None:
        self._vm = vm
        self._app = domain.DEFAULT_APP
        self._guest = guest
        self._scripts = scripts

    def read_elements(self) -> tuple[device_domain.Element, ...]:
        return self._read_screen(_APOLLO).elements_found()

    def screen_size(self) -> tuple[int, int]:
        shown = self._read_screen(_APOLLO)
        return shown.width, shown.height

    def press(self, shortcut: str) -> None:
        self._guest.press(self._vm, keys.parse_chord(shortcut))

    def paste(self, text: str) -> None:
        self._guest.copy_text(self._vm, text)
        self.press("cmd+v")

    def click(self, point: device_domain.Point) -> None:
        at = domain.Point(point.x, point.y)
        self._guest.click(self._vm, domain.Click(at, "left", 1))

    def drag(self, start: device_domain.Point, end: device_domain.Point) -> None:
        self._guest.drag(
            self._vm,
            domain.Drag(
                domain.Point(start.x, start.y),
                domain.Point(end.x, end.y),
                _DRAG_SECONDS,
            ),
        )

    def start_app(self) -> None:
        self._guest.open_app(self._vm, domain.AppStart(self._app, {}, ()))

    def show_app(self) -> None:
        self._run("show_app.sh", self._app)

    def quit_app(self) -> None:
        self._run("quit_app.sh", self._app)

    def write_preferences(self, values: Mapping[str, bool | int | str | None]) -> None:
        self._run("use_preferences.py", "write", self._app, json.dumps(dict(values)))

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

    def allow_microphone(self) -> None:
        self._guest.grant_permissions(self._vm, self._app)

    def forget_microphone_answer(self) -> None:
        self._run("ask_for_microphone.sh", self._app)

    def read_question(self) -> tuple[device_domain.Element, ...]:
        return self._read_screen(_QUESTIONS).elements_found()

    def screenshot(self, output: pathlib.Path) -> None:
        self._guest.take_picture(self._vm, output)

    def _read_screen(self, bundle_id: str) -> _Shown:
        return _Shown.model_validate_json(self._run("read_elements.swift", bundle_id))

    def _run(self, script: str, *args: str) -> bytes:
        return self._scripts.run(self._vm, script, *args).stdout
