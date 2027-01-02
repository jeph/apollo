from __future__ import annotations

import dataclasses
from typing import TYPE_CHECKING, Literal, Protocol

if TYPE_CHECKING:
    import pathlib
    from collections.abc import Callable, Mapping

    from apollo_dev.device import domain as device_domain
    from apollo_dev.live_scenes import app_preferences, mac_stage, shared_stage, stage
    from apollo_dev.mac import domain as mac_domain

type Outcome = Literal["passed", "failed", "not scripted"]


class SceneFailedError(RuntimeError):
    pass


class UnknownSceneError(ValueError):
    pass


@dataclasses.dataclass(frozen=True)
class Options:
    names: tuple[str, ...] = ()
    output: pathlib.Path | None = None


@dataclasses.dataclass(frozen=True)
class Scene[S: shared_stage.SharedStage]:
    name: str
    expects: tuple[str, ...]
    play: Callable[[S], None]


@dataclasses.dataclass(frozen=True)
class AndroidScene(Scene["stage.Stage"]):
    not_on_mac: str = ""
    """Why, unless its chapter says so."""


class SharedScene(Scene["shared_stage.SharedStage"]):
    """A scene that Android and the Mac play the same way."""


class MacScene(Scene["mac_stage.MacStage"]):
    pass


def scene(
    name: str, *expects: str, not_on_mac: str = ""
) -> Callable[[Callable[[stage.Stage], None]], AndroidScene]:
    return lambda play: AndroidScene(name, expects, play, not_on_mac)


def shared_scene(
    name: str, *expects: str
) -> Callable[[Callable[[shared_stage.SharedStage], None]], SharedScene]:
    return lambda play: SharedScene(name, expects, play)


def mac_scene(
    name: str, *expects: str
) -> Callable[[Callable[[mac_stage.MacStage], None]], MacScene]:
    return lambda play: MacScene(name, expects, play)


@dataclasses.dataclass(frozen=True)
class OpenScene:
    """A scene that no script plays yet, and why."""

    name: str
    expects: tuple[str, ...]
    reason: str


type AnyScene = AndroidScene | SharedScene | MacScene | OpenScene


@dataclasses.dataclass(frozen=True)
class Chapter:
    title: str
    scenes: tuple[AnyScene, ...]
    not_on_mac: str = ""

    def on_android(self) -> tuple[AndroidScene | SharedScene | OpenScene, ...]:
        return tuple(it for it in self.scenes if not isinstance(it, MacScene))

    def on_mac(self) -> tuple[SharedScene | MacScene, ...]:
        return tuple(it for it in self.scenes if isinstance(it, SharedScene | MacScene))


@dataclasses.dataclass(frozen=True)
class Result:
    name: str
    outcome: Outcome
    reason: str = ""
    seconds: float = 0.0
    load: float = 0.0
    pictures: tuple[str, ...] = ()


class SceneDriver(Protocol):
    def read_windows(self, serial: str) -> tuple[device_domain.Element, ...]: ...

    def shell(self, serial: str, command: str) -> str: ...

    def console(self, serial: str, command: str) -> None: ...

    def screenshot(self, serial: str, output: pathlib.Path) -> None: ...


Permission = Literal["ScreenCapture", "PostEvent"]
"""As macOS calls them. Who may post events may also use other apps."""


@dataclasses.dataclass(frozen=True)
class Frame:
    """Of a window, in points from the top left corner of the display."""

    left: float
    top: float
    width: float
    height: float

    def contains(self, point: device_domain.Point) -> bool:
        return (
            self.left <= point.x < self.left + self.width
            and self.top <= point.y < self.top + self.height
        )


@dataclasses.dataclass(frozen=True)
class WindowChange:
    """Apollo's windows on the screen from this moment on, in the Mac's own time."""

    at: int
    """Milliseconds since 1970."""

    frames: tuple[Frame, ...]


class MacDriver(Protocol):
    """One Mac in a VM with the app on it."""

    def read_elements(self) -> tuple[device_domain.Element, ...]: ...

    def read_menu_bar(self) -> tuple[device_domain.Element, ...]:
        """Read the app's icon in the menu bar, and its menu if that is open."""

    def press(self, shortcut: str) -> None: ...

    def paste(self, text: str) -> None: ...

    def click(self, point: device_domain.Point) -> None: ...

    def move_pointer(
        self, start: device_domain.Point, end: device_domain.Point
    ) -> None: ...

    def drag(self, start: device_domain.Point, end: device_domain.Point) -> None: ...

    def drag_until_snapped(
        self, start: device_domain.Point, target: device_domain.Point
    ) -> None:
        """Let go once the dragged window snaps to the target."""

    def drag_and_hold(
        self,
        start: device_domain.Point,
        end: device_domain.Point,
        held_seconds: float,
    ) -> None:
        """Drag slowly, and keep the button down at the end for this long."""

    def screen_size(self) -> tuple[int, int]: ...

    def work_area(self) -> Frame:
        """Find the part of the screen free of the menu bar and Dock."""

    def start_app(self) -> None: ...

    def show_app(self) -> None: ...

    def quit_app(self) -> None: ...

    def crash_app(self) -> None:
        """End it the way a fault in its own code would."""

    def write_preferences(
        self, values: Mapping[str, app_preferences.Value | None]
    ) -> None:
        """Set these while the app is not running. None forgets one."""

    def preference_names(self) -> frozenset[str]: ...

    def uses_microphone(self) -> bool: ...

    def choose_microphone(self, uid: str) -> None: ...

    def hum(self, uid: str) -> None:
        """Play a tone that only this microphone hears, instead of an earlier one."""

    def stop_humming(self) -> None: ...

    def set_offline(self, *, is_offline: bool) -> None: ...

    def grant_permissions(self) -> None: ...

    def forget_microphone_answer(self) -> None: ...

    def read_screen(self) -> mac_domain.Screen: ...

    def read_app(self, bundle_id: str) -> tuple[device_domain.Element, ...]: ...

    def open_page(self, url: str) -> None: ...

    def fill_screen_with_page(self) -> None: ...

    def keeps_display_on(self) -> bool:
        """Tell whether the app keeps macOS from turning it off."""

    def held_input(self) -> tuple[str, ...]:
        """Name the buttons and modifier keys that are down for every app."""

    def choose_keyboard(self, layout: str) -> None: ...

    def watch_windows(self) -> None: ...

    def watched_windows(self) -> tuple[WindowChange, ...]:
        """Say what has changed since [watch_windows]."""

    def cover_screen(self) -> None:
        """Hide everything from the user, while clicks still go through."""

    def resize_screen(self) -> None: ...

    def undo_screen(self) -> None:
        """End [watch_windows], [cover_screen] and [resize_screen]."""

    def lock(self) -> None: ...

    def is_locked(self) -> bool: ...

    def turn_display_off(self) -> None: ...

    def start_screen_saver(self) -> None: ...

    def unlock(self) -> None:
        """End the screen saver and turn the display on again too."""

    def take_permission(self, permission: Permission) -> None: ...

    def release_input(self) -> None:
        """Let go of every button and modifier key."""

    def close_apps(self) -> None:
        """End the apps that scenes work in, without what was open in them."""

    def read_question(self) -> tuple[device_domain.Element, ...]:
        """Read what macOS itself asks in front of the app."""

    def screenshot(self, output: pathlib.Path) -> None: ...


class Hermes(Protocol):
    def finish_work(self) -> None: ...
