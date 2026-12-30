from __future__ import annotations

import dataclasses
from typing import TYPE_CHECKING, Protocol

from apollo_dev.stack import domain as stack_domain

if TYPE_CHECKING:
    import pathlib
    from collections.abc import Callable

AVD_PREFIX = "apollo-"
DEFAULT_ANDROID = "37"
DEFAULT_RECORD_SECONDS = 10
MAX_RECORD_SECONDS = 180
BOOT_TIMEOUT_SECONDS = 600.0
LABEL_TIMEOUT_SECONDS = 20.0
PAIRING_TIMEOUT_SECONDS = 90.0
_POLL_SECONDS = 1.0

_PAIRING_TAPS = (
    "Pair with Hermes",
    "Paste pairing code",
    "Paste from clipboard",
    "Pair with Hermes",
)
_AFTER_PAIRING = "Continue"


class DeviceError(RuntimeError):
    pass


class ScreenUnreadableError(DeviceError):
    pass


@dataclasses.dataclass(frozen=True)
class Emulator:
    avd: str
    pid: int
    console_port: int
    grpc_port: int

    @property
    def serial(self) -> str:
        return f"emulator-{self.console_port}"


@dataclasses.dataclass(frozen=True)
class Point:
    x: int
    y: int


@dataclasses.dataclass(frozen=True)
class Element:
    labels: tuple[str, ...]
    center: Point


@dataclasses.dataclass(frozen=True)
class DeviceInfo:
    task_id: str
    serial: str
    android: int


@dataclasses.dataclass(frozen=True)
class InstalledApp:
    task_id: str
    serial: str
    apk: str


@dataclasses.dataclass(frozen=True)
class PairedDevice:
    task_id: str
    serial: str
    device_id: str


@dataclasses.dataclass(frozen=True)
class Tapped:
    task_id: str
    serial: str
    label: str
    at: Point


@dataclasses.dataclass(frozen=True)
class SavedFile:
    task_id: str
    serial: str
    output: str


@dataclasses.dataclass(frozen=True)
class DeviceRemoved:
    task_id: str
    status: str


class Emulators(Protocol):
    def find(self, avd: str) -> Emulator | None: ...

    def start(self, avd: str, android: str) -> Emulator: ...

    def remove(self, avd: str) -> None: ...

    def recent_log(self, avd: str) -> str: ...


class DeviceDriver(Protocol):
    def is_booted(self, serial: str) -> bool: ...

    def android_version(self, serial: str) -> int: ...

    def install(
        self, serial: str, apk: pathlib.Path, *, should_grant: bool
    ) -> None: ...

    def relaunch_app(self, serial: str) -> None: ...

    def allow_local_network(self, serial: str) -> None: ...

    def read_screen(self, serial: str) -> tuple[Element, ...]: ...

    def tap(self, serial: str, point: Point) -> None: ...

    def screenshot(self, serial: str, output: pathlib.Path) -> None: ...

    def record(self, serial: str, output: pathlib.Path, seconds: int) -> None: ...


class Clipboard(Protocol):
    def write(self, emulator: Emulator, text: str) -> None: ...


class PairingHost(Protocol):
    def issue_code(self, task_id: str) -> str: ...

    def paired_device_ids(self, task_id: str) -> frozenset[str]: ...


class Clock(Protocol):
    def now(self) -> float: ...

    def sleep(self, seconds: float) -> None: ...


def avd_name(task_id: str) -> str:
    return f"{AVD_PREFIX}{stack_domain.validate_task_id(task_id)}"


def find_by_label(screen: tuple[Element, ...], label: str) -> tuple[Element, ...]:
    def has_whole(element: Element) -> bool:
        return label in element.labels

    def has_line(element: Element) -> bool:
        return any(label in text.splitlines() for text in element.labels)

    def has_part(element: Element) -> bool:
        return any(label in text for text in element.labels)

    for matches in (has_whole, has_line, has_part):
        by_place = {element.center: element for element in screen if matches(element)}
        if by_place:
            return tuple(by_place.values())
    return ()


def describe(screen: tuple[Element, ...]) -> str:
    texts = [repr(label) for element in screen for label in element.labels]
    return ", ".join(dict.fromkeys(texts)) or "no text"


@dataclasses.dataclass(frozen=True)
class DevicePorts:
    emulators: Emulators
    driver: DeviceDriver
    clipboard: Clipboard
    pairing: PairingHost
    clock: Clock


class DeviceController:
    def __init__(self, ports: DevicePorts) -> None:
        self._emulators = ports.emulators
        self._driver = ports.driver
        self._clipboard = ports.clipboard
        self._pairing = ports.pairing
        self._clock = ports.clock

    def up(self, task_id: str, android: str | None = None) -> DeviceInfo:
        avd = avd_name(task_id)
        emulator = self._emulators.start(
            avd, DEFAULT_ANDROID if android is None else android
        )
        self._wait_for_boot(emulator)
        running = self._driver.android_version(emulator.serial)
        if android is not None and int(android.partition(".")[0]) != running:
            msg = (
                f"The device for {task_id!r} already runs Android API {running}. "
                f"Run 'device down {task_id}' first to switch to {android}."
            )
            raise DeviceError(msg)
        return DeviceInfo(task_id, emulator.serial, running)

    def install(
        self, task_id: str, apk: pathlib.Path, *, should_grant: bool
    ) -> InstalledApp:
        serial = self.find(task_id).serial
        self._driver.install(serial, apk, should_grant=should_grant)
        return InstalledApp(task_id, serial, str(apk))

    def pair(self, task_id: str) -> PairedDevice:
        emulator = self.find(task_id)
        known = self._pairing.paired_device_ids(task_id)
        self._clipboard.write(emulator, self._pairing.issue_code(task_id))
        self._driver.relaunch_app(emulator.serial)
        self._driver.allow_local_network(emulator.serial)
        for label in _PAIRING_TAPS:
            self._tap_label(emulator.serial, label)
        device_id = self._wait_for_new_device(task_id, emulator.serial, known)
        self._tap_label(emulator.serial, _AFTER_PAIRING)
        return PairedDevice(task_id, emulator.serial, device_id)

    def tap(self, task_id: str, label: str, nth: int | None = None) -> Tapped:
        if not label.strip():
            msg = "The label to tap can't be empty."
            raise stack_domain.InvalidArgumentError(msg)
        serial = self.find(task_id).serial
        point = self._tap_label(serial, label, nth)
        return Tapped(task_id, serial, label, point)

    def shot(self, task_id: str, output: pathlib.Path) -> SavedFile:
        return self._save(task_id, output, self._driver.screenshot)

    def record(self, task_id: str, output: pathlib.Path, seconds: int) -> SavedFile:
        if not 1 <= seconds <= MAX_RECORD_SECONDS:
            msg = f"Record between 1 and {MAX_RECORD_SECONDS} seconds, not {seconds}."
            raise stack_domain.InvalidArgumentError(msg)
        return self._save(
            task_id,
            output,
            lambda serial, path: self._driver.record(serial, path, seconds),
        )

    def find(self, task_id: str) -> Emulator:
        emulator = self._emulators.find(avd_name(task_id))
        if emulator is None:
            msg = f"No device is running for {task_id!r}. Run 'device up {task_id}'."
            raise DeviceError(msg)
        return emulator

    def down(self, task_id: str) -> DeviceRemoved:
        self._emulators.remove(avd_name(task_id))
        return DeviceRemoved(task_id, "down")

    def _save(
        self,
        task_id: str,
        output: pathlib.Path,
        capture: Callable[[str, pathlib.Path], None],
    ) -> SavedFile:
        serial = self.find(task_id).serial
        capture(serial, output)
        return SavedFile(task_id, serial, str(output))

    def _wait_for_boot(self, emulator: Emulator) -> None:
        deadline = self._clock.now() + BOOT_TIMEOUT_SECONDS
        while not self._driver.is_booted(emulator.serial):
            if self._emulators.find(emulator.avd) is None:
                msg = (
                    f"The emulator {emulator.avd!r} stopped while booting:\n"
                    f"{self._emulators.recent_log(emulator.avd)}"
                )
                raise DeviceError(msg)
            if self._clock.now() >= deadline:
                msg = (
                    f"{emulator.serial} did not boot within "
                    f"{BOOT_TIMEOUT_SECONDS:.0f} s. It is still running, so "
                    "'device up' can be run again to keep waiting."
                )
                raise DeviceError(msg)
            self._clock.sleep(_POLL_SECONDS)

    def _tap_label(self, serial: str, label: str, nth: int | None = None) -> Point:
        point = self._locate(serial, label, nth)
        self._driver.tap(serial, point)
        return point

    def _locate(self, serial: str, label: str, nth: int | None) -> Point:
        deadline = self._clock.now() + LABEL_TIMEOUT_SECONDS
        previous: tuple[Element, ...] = ()
        while True:
            try:
                screen = self._driver.read_screen(serial)
            except ScreenUnreadableError as error:
                seen = str(error)
                found: tuple[Element, ...] = ()
            else:
                seen = describe(screen)
                found = find_by_label(screen, label)
            if found and found == previous:
                return _choose(found, label, nth)
            if self._clock.now() >= deadline:
                msg = f"Found nothing to tap labelled {label!r}. On screen: {seen}"
                raise DeviceError(msg)
            previous = found
            self._clock.sleep(0 if found else _POLL_SECONDS)

    def _wait_for_new_device(
        self, task_id: str, serial: str, known: frozenset[str]
    ) -> str:
        deadline = self._clock.now() + PAIRING_TIMEOUT_SECONDS
        while True:
            added = self._pairing.paired_device_ids(task_id) - known
            if added:
                return min(added)
            if self._clock.now() >= deadline:
                screen = describe(self._driver.read_screen(serial))
                msg = f"Hermes did not see the device pair. On screen: {screen}"
                raise DeviceError(msg)
            self._clock.sleep(_POLL_SECONDS)


def _choose(found: tuple[Element, ...], label: str, nth: int | None) -> Point:
    if nth is None and len(found) > 1:
        choices = ", ".join(
            f"{index}: {' / '.join(element.labels)!r} "
            f"at ({element.center.x}, {element.center.y})"
            for index, element in enumerate(found, 1)
        )
        msg = f"{len(found)} things match {label!r}. Pick one with --nth: {choices}"
        raise DeviceError(msg)
    index = 1 if nth is None else nth
    if index > len(found):
        msg = f"Only {len(found)} match {label!r}, so there is no --nth {index}."
        raise DeviceError(msg)
    return found[index - 1].center
