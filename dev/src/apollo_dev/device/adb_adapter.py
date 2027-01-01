from __future__ import annotations

import contextlib
import uuid
from typing import TYPE_CHECKING

from apollo_dev import commands, output_files
from apollo_dev.device import domain, processes, screen_xml
from apollo_dev.stack import domain as stack_domain

if TYPE_CHECKING:
    import pathlib
    import subprocess

APP_PACKAGE = "io.jeph.apollo.dev"
APP_ACTIVITY = f"{APP_PACKAGE}/io.jeph.apollo.MainActivity"
_PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"
_INSTRUMENTATION_OK = b"INSTRUMENTATION_CODE: -1"
_QUICK_SECONDS = 60.0
_INSTALL_SECONDS = 600.0


class AdbDriver:
    def __init__(self, adb: str) -> None:
        self._adb = adb

    def is_booted(self, serial: str) -> bool:
        try:
            completed = self._run(serial, "shell", "getprop", "sys.boot_completed")
        except domain.DeviceError:
            return False
        return completed.stdout.strip() == b"1"

    def android_version(self, serial: str) -> int:
        completed = self._check(serial, "shell", "getprop", "ro.build.version.sdk")
        return int(completed.stdout)

    def install(self, serial: str, apk: pathlib.Path, *, should_grant: bool) -> None:
        if not apk.is_file():
            msg = f"No APK at {str(apk)!r}. Build it first, or pass its path."
            raise stack_domain.InvalidArgumentError(msg)
        flags = ("-r", "-g") if should_grant else ("-r",)
        self._check(
            serial, "install", *flags, str(apk), timeout_seconds=_INSTALL_SECONDS
        )

    def relaunch_app(self, serial: str) -> None:
        completed = self._run(
            serial, "shell", "am", "start", "-S", "-W", "-n", APP_ACTIVITY
        )
        if completed.returncode != 0:
            msg = (
                f"{APP_PACKAGE} did not start: {commands.failure_text(completed)}. "
                "Install a dev build with 'device install' first."
            )
            raise domain.DeviceError(msg)

    def allow_local_network(self, serial: str) -> None:
        self.shell(
            serial, f"pm grant {APP_PACKAGE} android.permission.ACCESS_LOCAL_NETWORK"
        )

    def read_screen(self, serial: str) -> tuple[domain.Element, ...]:
        completed = self._run(serial, "exec-out", "uiautomator", "dump", "/dev/tty")
        return screen_xml.parse(completed.stdout or completed.stderr)

    def read_windows(self, serial: str) -> tuple[domain.Element, ...]:
        remote = f"/sdcard/apollo-dev-{uuid.uuid4().hex}.xml"
        dump = f"uiautomator dump --windows {remote} >&2; cat {remote}; rm -f {remote}"
        completed = self._run(serial, "exec-out", dump)
        return screen_xml.parse(completed.stdout)

    def shell(self, serial: str, command: str) -> str:
        completed = self._check(serial, "shell", command)
        return completed.stdout.decode(errors="replace")

    def console(self, serial: str, command: str) -> None:
        self._check(serial, "emu", *command.split())

    def tap(self, serial: str, point: domain.Point) -> None:
        self._check(serial, "shell", "input", "tap", str(point.x), str(point.y))

    def screenshot(self, serial: str, output: pathlib.Path) -> None:
        output_files.require_folder(output)
        completed = self._check(serial, "exec-out", "screencap", "-p")
        start = completed.stdout.find(_PNG_SIGNATURE)
        if start < 0:
            msg = f"screencap returned no image: {commands.failure_text(completed)}"
            raise domain.DeviceError(msg)
        output.write_bytes(completed.stdout[start:])

    def instrument(self, serial: str, component: str, timeout_seconds: float) -> None:
        """Run an instrumentation, for which Android starts its app again."""
        completed = self._check(
            serial,
            "shell",
            f"am instrument -w {component}",
            timeout_seconds=timeout_seconds,
        )
        if _INSTRUMENTATION_OK not in completed.stdout.splitlines():
            msg = f"{component} failed: {commands.failure_text(completed)}"
            raise domain.DeviceError(msg)

    def pull(self, serial: str, remote: str, output: pathlib.Path) -> None:
        self._check(serial, "pull", remote, str(output))

    def record(self, serial: str, output: pathlib.Path, seconds: int) -> None:
        output_files.require_folder(output)
        remote = f"/sdcard/apollo-dev-{uuid.uuid4().hex}.mp4"
        try:
            self._check(
                serial,
                "shell",
                "screenrecord",
                "--time-limit",
                str(seconds),
                remote,
                timeout_seconds=seconds + _QUICK_SECONDS,
            )
            self.pull(serial, remote, output)
        finally:
            with contextlib.suppress(domain.DeviceError):
                self._run(serial, "shell", "rm", "-f", remote)

    def _run(
        self, serial: str, *args: str, timeout_seconds: float = _QUICK_SECONDS
    ) -> subprocess.CompletedProcess[bytes]:
        return processes.run(
            [self._adb, "-s", serial, *args], timeout_seconds=timeout_seconds
        )

    def _check(
        self, serial: str, *args: str, timeout_seconds: float = _QUICK_SECONDS
    ) -> subprocess.CompletedProcess[bytes]:
        completed = self._run(serial, *args, timeout_seconds=timeout_seconds)
        if completed.returncode != 0:
            msg = (
                f"adb {args[0]} failed on {serial}: {commands.failure_text(completed)}"
            )
            raise domain.DeviceError(msg)
        return completed
