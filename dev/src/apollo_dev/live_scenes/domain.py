from __future__ import annotations

import dataclasses
from typing import TYPE_CHECKING, Literal, Protocol

if TYPE_CHECKING:
    import pathlib
    from collections.abc import Callable

    from apollo_dev.device import domain as device_domain
    from apollo_dev.live_scenes import stage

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
class Scene:
    name: str
    expects: tuple[str, ...]
    play: Callable[[stage.Stage], None]


def scene(name: str, *expects: str) -> Callable[[Callable[[stage.Stage], None]], Scene]:
    def direct(play: Callable[[stage.Stage], None]) -> Scene:
        return Scene(name, expects, play)

    return direct


@dataclasses.dataclass(frozen=True)
class OpenScene:
    """A scene that no script plays yet, and why."""

    name: str
    expects: tuple[str, ...]
    reason: str


@dataclasses.dataclass(frozen=True)
class Chapter:
    title: str
    scenes: tuple[Scene | OpenScene, ...]


@dataclasses.dataclass(frozen=True)
class Result:
    name: str
    outcome: Outcome
    reason: str = ""
    seconds: float = 0.0
    load: float = 0.0
    pictures: tuple[str, ...] = ()


class ScenePhone(Protocol):
    def read_windows(self, serial: str) -> tuple[device_domain.Element, ...]: ...

    def shell(self, serial: str, command: str) -> str: ...

    def console(self, serial: str, command: str) -> None: ...

    def screenshot(self, serial: str, output: pathlib.Path) -> None: ...


class Hermes(Protocol):
    def finish_work(self) -> None: ...


class Machine(Protocol):
    def load(self) -> float: ...
