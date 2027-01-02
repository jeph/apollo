from __future__ import annotations

import dataclasses
import enum
from typing import TYPE_CHECKING, Literal, Protocol

from apollo_dev.mac import keys
from apollo_dev.stack import domain as stack_domain

if TYPE_CHECKING:
    import pathlib
    from collections.abc import Callable, Mapping
    from contextlib import AbstractContextManager

VM_PREFIX = "apollo-"
DEFAULT_APP = "Apollo Dev.app"
DEFAULT_RECORD_SECONDS = 10
MAX_RECORD_SECONDS = 180
DEFAULT_DRAG_SECONDS = 0.5
MAX_DRAG_SECONDS = 60.0
SLOT_TIMEOUT_SECONDS = 3600.0
BOOT_TIMEOUT_SECONDS = 600.0
PAIRING_TIMEOUT_SECONDS = 90.0
WINDOW_TIMEOUT_SECONDS = 60.0
_SETTLE_SECONDS = 3.0
_PAIRING_RETRY_SECONDS = 30.0
_PAIRING_KEYS = ("cmd+a", "cmd+v", "return")
_SLOT_POLL_SECONDS = 3.0
_BOOT_POLL_SECONDS = 1.0


MouseButton = Literal["left", "right"]


class MacError(RuntimeError):
    pass


class LaunchState(enum.Enum):
    RUNNING = enum.auto()
    REFUSED = enum.auto()
    STOPPED = enum.auto()


class VmState(enum.Enum):
    MISSING = enum.auto()
    STOPPED = enum.auto()
    RUNNING = enum.auto()


@dataclasses.dataclass(frozen=True)
class AppStart:
    app: str
    environment: Mapping[str, str]
    arguments: tuple[str, ...]


@dataclasses.dataclass(frozen=True)
class StartedApp:
    pid: int
    log: str


@dataclasses.dataclass(frozen=True)
class MacInfo:
    task_id: str
    vm: str


@dataclasses.dataclass(frozen=True)
class InstalledApp:
    task_id: str
    vm: str
    app: str


@dataclasses.dataclass(frozen=True)
class RunningApp:
    task_id: str
    vm: str
    app: str
    pid: int
    log: str


@dataclasses.dataclass(frozen=True)
class SavedFile:
    task_id: str
    vm: str
    output: str


@dataclasses.dataclass(frozen=True)
class Point:
    x: int
    y: int


@dataclasses.dataclass(frozen=True)
class Click:
    at: Point
    button: MouseButton
    times: int


@dataclasses.dataclass(frozen=True)
class Drag:
    start: Point
    end: Point
    seconds: float


@dataclasses.dataclass(frozen=True)
class Window:
    id: int
    app: str
    pid: int
    title: str
    layer: int
    opacity: float
    x: float
    y: float
    width: float
    height: float


@dataclasses.dataclass(frozen=True)
class Screen:
    front_app: str | None
    windows: tuple[Window, ...]


@dataclasses.dataclass(frozen=True)
class Pressed:
    task_id: str
    vm: str
    keys: str


@dataclasses.dataclass(frozen=True)
class Clicked:
    task_id: str
    vm: str
    click: Click


@dataclasses.dataclass(frozen=True)
class Dragged:
    task_id: str
    vm: str
    drag: Drag


@dataclasses.dataclass(frozen=True)
class ListedWindows:
    task_id: str
    vm: str
    front_app: str | None
    windows: tuple[Window, ...]


@dataclasses.dataclass(frozen=True)
class StackPorts:
    tcp: tuple[int, ...]
    udp: tuple[int, ...]


@dataclasses.dataclass(frozen=True)
class PairedMac:
    task_id: str
    vm: str
    device_id: str


@dataclasses.dataclass(frozen=True)
class MacSound:
    task_id: str
    vm: str
    played: str | None


@dataclasses.dataclass(frozen=True)
class MacRemoved:
    task_id: str
    status: str


class Launch(Protocol):
    def state(self) -> LaunchState: ...

    def log(self) -> str: ...


class Machines(Protocol):
    def reserve(self, vm: str) -> AbstractContextManager[None]: ...

    def state(self, vm: str) -> VmState: ...

    def address(self, vm: str) -> str: ...

    def clone(self, vm: str) -> None: ...

    def launch(self, vm: str) -> Launch: ...

    def remove(self, vm: str) -> None: ...

    def remove_and_end_launch(self, vm: str) -> None: ...


class Guest(Protocol):
    def has_desktop(self, vm: str) -> bool: ...

    def prepare_desktop(self, vm: str) -> None: ...

    def install(self, vm: str, app: pathlib.Path) -> None: ...

    def grant_permissions(self, vm: str, app: str) -> None: ...

    def open_app(self, vm: str, start: AppStart) -> StartedApp: ...

    def take_picture(self, vm: str, output: pathlib.Path) -> None: ...

    def record_video(self, vm: str, output: pathlib.Path, seconds: int) -> None: ...

    def press(self, vm: str, chord: keys.Chord) -> None: ...

    def copy_text(self, vm: str, text: str) -> None: ...

    def forget_pairing(self, vm: str, app: str) -> None: ...

    def set_up_sound(self, vm: str) -> None: ...

    def play_into_microphone(self, vm: str, file: pathlib.Path) -> None: ...

    def click(self, vm: str, click: Click) -> None: ...

    def drag(self, vm: str, drag: Drag) -> None: ...

    def read_screen(self, vm: str) -> Screen: ...


class Bridges(Protocol):
    def connect(self, vm: str, address: str, ports: StackPorts) -> None: ...


class Stack(stack_domain.PairingHost, Protocol):
    def ports(self, task_id: str) -> StackPorts: ...


class Clock(Protocol):
    def now(self) -> float: ...

    def sleep(self, seconds: float) -> None: ...


def vm_name(task_id: str) -> str:
    return f"{VM_PREFIX}{stack_domain.validate_task_id(task_id)}"


@dataclasses.dataclass(frozen=True)
class MacPorts:
    machines: Machines
    guest: Guest
    bridges: Bridges
    stack: Stack
    clock: Clock
    report: Callable[[str], None]


class MacController:
    def __init__(self, ports: MacPorts) -> None:
        self._machines = ports.machines
        self._guest = ports.guest
        self._bridges = ports.bridges
        self._stack = ports.stack
        self._clock = ports.clock
        self._report = ports.report

    def up(self, task_id: str) -> MacInfo:
        vm = vm_name(task_id)
        with self._machines.reserve(vm):
            if self._machines.state(vm) is not VmState.MISSING:
                msg = (
                    f"The VM {vm!r} exists already. Use it, or run "
                    f"'mac down {task_id}' first for a fresh one."
                )
                raise MacError(msg)
            try:
                self._machines.clone(vm)
                self._boot(vm)
                self._guest.prepare_desktop(vm)
            except BaseException:
                self._machines.remove(vm)
                raise
        return MacInfo(task_id, vm)

    def install(
        self, task_id: str, app: pathlib.Path, *, should_grant: bool
    ) -> InstalledApp:
        if app.suffix != ".app" or not app.is_dir():
            msg = f"No .app at {str(app)!r}. Build it first, or pass its path."
            raise stack_domain.InvalidArgumentError(msg)
        vm = self._find(task_id)
        self._guest.install(vm, app)
        if should_grant:
            self._guest.grant_permissions(vm, app.name)
        return InstalledApp(task_id, vm, app.name)

    def run(self, task_id: str, start: AppStart) -> RunningApp:
        vm = self._find(task_id)
        started = self._guest.open_app(vm, start)
        return RunningApp(task_id, vm, start.app, started.pid, started.log)

    def shot(self, task_id: str, output: pathlib.Path) -> SavedFile:
        vm = self._find(task_id)
        self._guest.take_picture(vm, output)
        return SavedFile(task_id, vm, str(output))

    def record(self, task_id: str, output: pathlib.Path, seconds: int) -> SavedFile:
        if not 1 <= seconds <= MAX_RECORD_SECONDS:
            msg = f"Record between 1 and {MAX_RECORD_SECONDS} seconds, not {seconds}."
            raise stack_domain.InvalidArgumentError(msg)
        vm = self._find(task_id)
        self._guest.record_video(vm, output, seconds)
        return SavedFile(task_id, vm, str(output))

    def sound(self, task_id: str, file: pathlib.Path | None) -> MacSound:
        vm = self._find(task_id)
        if file is not None and not file.is_file():
            msg = f"There is no sound file {str(file)!r}."
            raise stack_domain.InvalidArgumentError(msg)
        self._guest.set_up_sound(vm)
        if file is not None:
            self._guest.play_into_microphone(vm, file)
        return MacSound(task_id, vm, None if file is None else str(file))

    def pair(self, task_id: str, app: str, stack_id: str) -> PairedMac:
        vm = self._find(task_id)
        known = self._stack.paired_device_ids(stack_id)
        self._bridges.connect(
            vm, self._machines.address(vm), self._stack.ports(stack_id)
        )
        self._guest.forget_pairing(vm, app)
        started = self._guest.open_app(vm, AppStart(app, {}, ()))
        self._wait_for_window(vm, started)
        self._guest.copy_text(vm, self._stack.issue_code(stack_id))
        try:
            device_id = self._enter_code(vm, stack_id, known)
        finally:
            self._guest.copy_text(vm, "")
        return PairedMac(task_id, vm, device_id)

    def press(self, task_id: str, shortcut: str) -> Pressed:
        chord = keys.parse_chord(shortcut)
        vm = self._find(task_id)
        self._guest.press(vm, chord)
        return Pressed(task_id, vm, shortcut)

    def click(self, task_id: str, click: Click) -> Clicked:
        vm = self._find(task_id)
        self._guest.click(vm, click)
        return Clicked(task_id, vm, click)

    def drag(self, task_id: str, drag: Drag) -> Dragged:
        if not 0 <= drag.seconds <= MAX_DRAG_SECONDS:
            msg = f"Drag for 0 to {MAX_DRAG_SECONDS:.0f} seconds, not {drag.seconds}."
            raise stack_domain.InvalidArgumentError(msg)
        vm = self._find(task_id)
        self._guest.drag(vm, drag)
        return Dragged(task_id, vm, drag)

    def windows(self, task_id: str) -> ListedWindows:
        vm = self._find(task_id)
        screen = self._guest.read_screen(vm)
        return ListedWindows(task_id, vm, screen.front_app, screen.windows)

    def down(self, task_id: str) -> MacRemoved:
        self._machines.remove_and_end_launch(vm_name(task_id))
        return MacRemoved(task_id, "down")

    def _find(self, task_id: str) -> str:
        vm = vm_name(task_id)
        state = self._machines.state(vm)
        if state is VmState.MISSING:
            msg = f"There is no Mac VM for {task_id!r}. Run 'mac up {task_id}'."
            raise MacError(msg)
        if state is VmState.STOPPED:
            msg = (
                f"The VM {vm!r} is not running. Run 'mac down {task_id}' and then "
                f"'mac up {task_id}' for a fresh one."
            )
            raise MacError(msg)
        return vm

    def _wait_for_window(self, vm: str, started: StartedApp) -> None:
        deadline = self._clock.now() + WINDOW_TIMEOUT_SECONDS
        while True:
            windows = self._guest.read_screen(vm).windows
            if any(window.pid == started.pid for window in windows):
                break
            if self._clock.now() >= deadline:
                msg = f"The app showed no window within {WINDOW_TIMEOUT_SECONDS:.0f} s."
                raise MacError(msg)
            self._clock.sleep(_BOOT_POLL_SECONDS)
        self._clock.sleep(_SETTLE_SECONDS)

    def _enter_code(self, vm: str, stack_id: str, known: frozenset[str]) -> str:
        deadline = self._clock.now() + PAIRING_TIMEOUT_SECONDS
        next_try = self._clock.now()
        while self._clock.now() < deadline:
            added = self._stack.paired_device_ids(stack_id) - known
            if added:
                return min(added)
            if self._clock.now() >= next_try:
                for shortcut in _PAIRING_KEYS:
                    self._guest.press(vm, keys.parse_chord(shortcut))
                next_try = self._clock.now() + _PAIRING_RETRY_SECONDS
            self._clock.sleep(_BOOT_POLL_SECONDS)
        msg = (
            "Hermes did not see the app pair. It has to show its pairing screen. "
            "Look at it with 'mac shot'."
        )
        raise MacError(msg)

    def _boot(self, vm: str) -> None:
        deadline = self._clock.now() + SLOT_TIMEOUT_SECONDS
        if self._reaches_desktop(vm):
            return
        self._report(
            "Waiting for a free VM. macOS runs two Mac VMs at a time, for all projects "
            "together. 'tart list' shows who has them."
        )
        while self._clock.now() < deadline:
            self._clock.sleep(_SLOT_POLL_SECONDS)
            if self._reaches_desktop(vm):
                return
        msg = f"No VM came free within {SLOT_TIMEOUT_SECONDS / 60:.0f} minutes."
        raise MacError(msg)

    def _reaches_desktop(self, vm: str) -> bool:
        launch = self._machines.launch(vm)
        deadline = self._clock.now() + BOOT_TIMEOUT_SECONDS
        while not self._guest.has_desktop(vm):
            state = launch.state()
            if state is LaunchState.REFUSED:
                return False
            if state is LaunchState.STOPPED:
                msg = f"The VM {vm!r} stopped while starting: {launch.log()}"
                raise MacError(msg)
            if self._clock.now() >= deadline:
                msg = f"{vm!r} showed no desktop within {BOOT_TIMEOUT_SECONDS:.0f} s."
                raise MacError(msg)
            self._clock.sleep(_BOOT_POLL_SECONDS)
        return True
