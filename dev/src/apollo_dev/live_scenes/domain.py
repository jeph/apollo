from __future__ import annotations

import dataclasses
from typing import TYPE_CHECKING, Literal, Protocol

if TYPE_CHECKING:
    import pathlib
    from collections.abc import Callable, Mapping

    from apollo_dev.device import domain as device_domain
    from apollo_dev.live_scenes import app_preferences, mac_stage, shared_stage, stage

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


class MacDriver(Protocol):
    """One Mac in a VM with the app on it."""

    def read_elements(self) -> tuple[device_domain.Element, ...]: ...

    def press(self, shortcut: str) -> None: ...

    def paste(self, text: str) -> None: ...

    def click(self, point: device_domain.Point) -> None: ...

    def drag(self, start: device_domain.Point, end: device_domain.Point) -> None: ...

    def screen_size(self) -> tuple[int, int]: ...

    def start_app(self) -> None: ...

    def show_app(self) -> None: ...

    def quit_app(self) -> None: ...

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

    def allow_microphone(self) -> None: ...

    def forget_microphone_answer(self) -> None: ...

    def read_question(self) -> tuple[device_domain.Element, ...]:
        """Read what macOS itself asks in front of the app."""

    def screenshot(self, output: pathlib.Path) -> None: ...


class Hermes(Protocol):
    def finish_work(self) -> None: ...
