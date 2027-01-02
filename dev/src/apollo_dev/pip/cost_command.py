from __future__ import annotations

import contextlib
import dataclasses
import hashlib
import shlex
import uuid
from typing import TYPE_CHECKING, TextIO

from apollo_dev.device import domain as device_domain
from apollo_dev.live_scenes import app_preferences, lines, stage
from apollo_dev.pip import cost_domain, cost_report

if TYPE_CHECKING:
    import pathlib
    from collections.abc import Callable, Generator

_BACKUP = "files/before-pip-cost.xml"
_AT_ONCE = 0

# He makes one of ten moves every 8 to 20 seconds.
_LONGER_AT_REST = 3
_FALLING_ASLEEP_SECONDS = 6
_SETTLING_SECONDS = 8
_SCREEN_OFF_SECONDS = 3
_STARTING_TO_TALK_SECONDS = 2
_SPARE_TALK_SECONDS = 180
_WORDS_PER_SECOND = 2.5
_ANIMATIONS = "global animator_duration_scale"


@dataclasses.dataclass(frozen=True)
class Builds:
    """The debug build writes his settings. With [before], both others take turns."""

    debug: pathlib.Path
    release: pathlib.Path
    before: pathlib.Path | None = None


@dataclasses.dataclass(frozen=True)
class Host:
    cores: int
    read_load: Callable[[], float]


@dataclasses.dataclass(frozen=True)
class Ports:
    device: stage.Stage
    tracer: cost_domain.Tracer
    install: Callable[[pathlib.Path], None]
    host: Host


def measure(
    ports: Ports,
    builds: Builds,
    options: cost_domain.Options,
    output: pathlib.Path,
    out: TextIO,
) -> int:
    outputs = {"after": output}
    releases = {"after": builds.release}
    if builds.before is not None:
        outputs["before"] = output.with_suffix(".before.json")
        releases["before"] = builds.before
    measurement = Measurement(ports, builds.debug, options)
    with measurement.borrow_device():
        setups = {name: measurement.inspect(apk) for name, apk in releases.items()}
        reports = {
            name: cost_domain.Report(setup, {}) for name, setup in setups.items()
        }
        for situation in options.situations:
            print(f"Measuring {situation} ...", file=out, flush=True)
            samples = measurement.measure(situation, releases)
            for name, report in reports.items():
                report.situations[situation] = tuple(samples[name])
                cost_report.save(report, outputs[name])
    if "before" in reports:
        return compare(outputs["before"], output, out)
    print(cost_report.costs(reports["after"]), file=out)
    return 0


def compare(before: pathlib.Path, after: pathlib.Path, out: TextIO) -> int:
    comparisons = cost_domain.compare(cost_report.load(before), cost_report.load(after))
    print(cost_report.changes(comparisons), file=out)
    return int(any(item.verdict in {"worse", "unclear"} for item in comparisons))


class Measurement:
    """Brings Pip into each situation, makes sure that he is in it, and measures."""

    def __init__(
        self, ports: Ports, debug: pathlib.Path, options: cost_domain.Options
    ) -> None:
        self._device = ports.device
        self._tracer = ports.tracer
        self._install = ports.install
        self._host = ports.host
        self._debug = debug
        self._options = options
        self._session = uuid.uuid4().hex
        self._situations = {
            cost_domain.Situation.REST: self._at_rest,
            cost_domain.Situation.IN_APOLLO: self._in_apollo,
            cost_domain.Situation.ASLEEP: self._asleep,
            cost_domain.Situation.BATTERY_SAVER: self._battery_saver,
            cost_domain.Situation.NO_ANIMATIONS: self._no_animations,
            cost_domain.Situation.SILENT_CALL: self._silent_call,
            cost_domain.Situation.TALKING: self._talking,
        }

    @contextlib.contextmanager
    def borrow_device(self) -> Generator[None]:
        try:
            yield
        finally:
            self._device.tidy_up()
            self._install(self._debug)
            self._device.restore_preferences(_BACKUP)

    def inspect(self, release: pathlib.Path) -> cost_domain.Setup:
        self._install(release)
        package = self._device.shell(f"dumpsys package {stage.APP}")
        flags = next(line for line in package.splitlines() if " flags=[" in line)
        if "DEBUGGABLE" in flags:
            msg = f"{release} is a debug build. Measure a release build."
            raise device_domain.DeviceError(msg)
        return cost_domain.Setup(
            session=self._session,
            apk_sha256=hashlib.sha256(release.read_bytes()).hexdigest(),
            app_version=package.partition("versionName=")[2].split(maxsplit=1)[0],
            android=self._device.shell("getprop ro.build.fingerprint").strip(),
            hat=self._options.hat,
            seconds=self._options.seconds,
            host_cores=self._host.cores,
        )

    def measure(
        self, situation: cost_domain.Situation, releases: dict[str, pathlib.Path]
    ) -> dict[str, list[cost_domain.Sample]]:
        """Let the builds take turns, and another one start each time."""
        self._write_settings(situation)
        samples: dict[str, list[cost_domain.Sample]] = {name: [] for name in releases}
        order = list(releases)
        for _ in range(self._options.repeats):
            order.reverse()
            for name in order:
                self._run(releases[name])
                with self._situations[situation]():
                    samples[name].append(self._sample(situation))
        return samples

    def _write_settings(self, situation: cost_domain.Situation) -> None:
        """Only a debug build lets them be written. A release keeps what it finds."""
        is_asleep = situation is cost_domain.Situation.ASLEEP
        self._install(self._debug)
        self._device.prepare(
            {
                "always": True,
                "pip.hat": self._options.hat,
                "pip.awake": _AT_ONCE if is_asleep else app_preferences.NEVER,
                "pip.sleepy": _AT_ONCE,
                app_preferences.QUIET_MINUTES: app_preferences.NEVER,
            },
            backup=_BACKUP,
        )

    def _run(self, release: pathlib.Path) -> None:
        self._install(release)
        # Android would otherwise compile his code bit by bit while it is measured.
        compiled = self._device.shell(f"cmd package compile -m speed -f {stage.APP}")
        if "Success" not in compiled:
            msg = f"Android could not compile the release build: {compiled.strip()}"
            raise device_domain.DeviceError(msg)
        self._device.allow_screen_access()
        self._device.restart_apollo()

    @contextlib.contextmanager
    def _at_rest(self) -> Generator[None]:
        """Let Pip forget how long he has been at rest, as he does unseen."""
        self._device.turn_screen_off()
        self._device.pause(_SCREEN_OFF_SECONDS)
        self._device.wake()
        self._device.pause(_SETTLING_SECONDS)
        yield

    @contextlib.contextmanager
    def _in_apollo(self) -> Generator[None]:
        self._device.open_apollo()
        with self._at_rest():
            yield

    @contextlib.contextmanager
    def _asleep(self) -> Generator[None]:
        with self._at_rest():
            self._device.pause(_FALLING_ASLEEP_SECONDS)
            yield

    @contextlib.contextmanager
    def _battery_saver(self) -> Generator[None]:
        device = self._device
        try:
            device.shell("cmd battery unplug")
            device.wait_until("Battery Saver", self._turns_on_battery_saver)
            with self._at_rest():
                yield
        finally:
            device.shell("cmd power set-mode 0; cmd battery reset")

    def _turns_on_battery_saver(self) -> bool:
        """Android refuses it until it has noticed that the device is unplugged."""
        setting = "cmd power set-mode 1; settings get global low_power"
        return self._device.shell(setting).strip() == "1"

    @contextlib.contextmanager
    def _no_animations(self) -> Generator[None]:
        device = self._device
        before = device.shell(f"settings get {_ANIMATIONS}").strip()
        try:
            device.shell(f"settings put {_ANIMATIONS} 0")
            with self._at_rest():
                yield
        finally:
            usual = "1" if before == "null" else before
            device.shell(f"settings put {_ANIMATIONS} {shlex.quote(usual)}")

    @contextlib.contextmanager
    def _silent_call(self) -> Generator[None]:
        with self._call():
            yield
            self._device.see_bubble("listening", seconds=0)

    @contextlib.contextmanager
    def _talking(self) -> Generator[None]:
        seconds = self._options.seconds * 2 + _SPARE_TALK_SECONDS
        speech = lines.voice_says("well " * round(seconds * _WORDS_PER_SECOND))
        with self._call(lines.CUE, speech):
            self._device.cue()
            self._device.see_bubble("talking")
            self._device.pause(_STARTING_TO_TALK_SECONDS)
            yield
            self._device.see_bubble("talking", seconds=0)

    @contextlib.contextmanager
    def _call(self, *steps: lines.VoiceStep) -> Generator[None]:
        device = self._device
        device.script_voice(*steps)
        device.start_live()
        try:
            device.pause(_SETTLING_SECONDS)
            yield
        finally:
            device.end_call()

    def _sample(self, situation: cost_domain.Situation) -> cost_domain.Sample:
        seconds = self._options.seconds
        if situation.is_rest:
            seconds *= _LONGER_AT_REST
        self._check_shown()
        self._device.shoot(situation)
        drawing = self._tracer.record_drawing(seconds)
        self._check_mood(situation, drawing.frames)
        allocated = self._tracer.record_allocations(seconds)
        self._check_shown()
        load = round(self._host.read_load(), 1)
        return cost_domain.sample(situation, drawing, allocated, seconds, load)

    def _check_shown(self) -> None:
        self._device.check(
            "Pip on the screen. Pair the app first",
            passed=self._device.shows_window(stage.APP),
        )

    def _check_mood(
        self, situation: cost_domain.Situation, frames: tuple[cost_domain.Frame, ...]
    ) -> None:
        is_lively = cost_domain.is_lively(frames)
        if situation.is_rest:
            self._device.check("Pip to be awake and to blink", passed=is_lively)
        if situation is cost_domain.Situation.ASLEEP:
            self._device.check("Pip to sleep without a move", passed=not is_lively)
