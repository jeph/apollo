from __future__ import annotations

import os
import pathlib
import shutil
import subprocess
import uuid
from typing import IO, TYPE_CHECKING

import pydantic

from apollo_dev import commands, output_files
from apollo_dev.mac import cost, domain, vm_files

if TYPE_CHECKING:
    from collections.abc import Iterator, Mapping

    from apollo_dev.mac import keys

_SCRIPTS = pathlib.Path(__file__).parent / "guest"
_APP_LOG = "/tmp/apollo-dev-app.log"  # noqa: S108 -- a path inside the throwaway VM
_MACOS_TAR = "/usr/bin/tar"
_PROBE_SECONDS = 30.0
_QUICK_SECONDS = 120.0
_LONG_SECONDS = 600.0
_SCREEN = pydantic.TypeAdapter(domain.Screen)
_USAGE = pydantic.TypeAdapter(cost.Usage)


def _open_arguments(start: domain.AppStart) -> Iterator[str]:
    for name, value in start.environment.items():
        yield from ("--env", f"{name}={value}")
    if start.arguments:
        yield from ("--args", *start.arguments)


def _setting_arguments(settings: Mapping[str, cost.Setting]) -> Iterator[str]:
    for key, value in settings.items():
        match value:
            case bool():
                yield from (key, "-bool", str(value).lower())
            case int():
                yield from (key, "-int", str(value))
            case str():
                yield from (key, "-string", value)


def _interpret(script: str) -> tuple[str, ...]:
    source = (_SCRIPTS / script).read_text(encoding="utf-8")
    if script.endswith(".swift"):
        return (*_interpret("run_swift.sh"), script.removesuffix(".swift"), source)
    if script.endswith(".js"):
        return ("osascript", "-l", "JavaScript", "-e", source)
    if script.endswith(".py"):
        return ("/usr/bin/python3", "-c", source)
    return ("bash", "-c", source, script)


class GuestScripts:
    """Runs the scripts beside this module in a VM."""

    def __init__(self, tart: str) -> None:
        self._tart = tart

    def run(
        self,
        vm: str,
        script: str,
        *args: str,
        stdout: IO[bytes] | None = None,
        timeout_seconds: float = _QUICK_SECONDS,
    ) -> subprocess.CompletedProcess[bytes]:
        try:
            completed = commands.run(
                [self._tart, "exec", vm, *_interpret(script), *args],
                timeout_seconds=timeout_seconds,
                stdout=subprocess.PIPE if stdout is None else stdout,
            )
        except commands.CommandError as error:
            msg = f"{script} got no answer from {vm!r} in {timeout_seconds:.0f} s."
            raise domain.MacError(msg) from error
        if completed.returncode != 0:
            msg = f"{script} failed in {vm!r}: {commands.failure_text(completed)}"
            raise domain.MacError(msg)
        return completed


class TartGuest:
    def __init__(self, tart: str, files: vm_files.VmFiles) -> None:
        self._tart = tart
        self._files = files
        self._scripts = GuestScripts(tart)

    def has_desktop(self, vm: str) -> bool:
        try:
            completed = commands.run(
                [self._tart, "exec", vm, "pgrep", "-x", "Finder"],
                timeout_seconds=_PROBE_SECONDS,
            )
        except commands.CommandError:
            return False
        return completed.returncode == 0

    def prepare_desktop(self, vm: str) -> None:
        self._scripts.run(vm, "prepare_desktop.sh", timeout_seconds=_LONG_SECONDS)

    def install(self, vm: str, app: pathlib.Path) -> None:
        source = app.resolve()
        archive = self._new_shared_file(vm, ".tar")
        try:
            self._pack(source, archive)
            self._scripts.run(
                vm,
                "install_app.sh",
                source.name,
                str(vm_files.GUEST_INBOX / archive.name),
                timeout_seconds=_LONG_SECONDS,
            )
        finally:
            archive.unlink(missing_ok=True)

    def grant_permissions(self, vm: str, app: str) -> None:
        self._scripts.run(vm, "grant_permissions.sh", app)

    def open_app(self, vm: str, start: domain.AppStart) -> domain.StartedApp:
        completed = self._scripts.run(
            vm, "open_app.sh", start.app, _APP_LOG, *_open_arguments(start)
        )
        return domain.StartedApp(int(completed.stdout), _APP_LOG)

    def take_picture(self, vm: str, output: pathlib.Path) -> None:
        self._save(vm, output, "take_picture.sh")

    def record_video(self, vm: str, output: pathlib.Path, seconds: int) -> None:
        self._save(
            vm,
            output,
            "record_video.sh",
            str(seconds),
            timeout_seconds=seconds + _QUICK_SECONDS,
        )

    def press(self, vm: str, chord: keys.Chord) -> None:
        self._scripts.run(vm, "press_keys.js", str(chord.key_code), *chord.modifiers)

    def copy_text(self, vm: str, text: str) -> None:
        self._scripts.run(vm, "copy_text.sh", text)

    def forget_pairing(self, vm: str, app: str) -> None:
        self._scripts.run(vm, "forget_pairing.sh", app)

    def set_up_sound(self, vm: str) -> None:
        self._scripts.run(vm, "set_up_sound.py", timeout_seconds=_LONG_SECONDS)

    def play_into_microphone(self, vm: str, file: pathlib.Path) -> None:
        shared = self._new_shared_file(vm, file.suffix)
        try:
            shutil.copyfile(file, shared)
            self._scripts.run(
                vm,
                "play_into_microphone.js",
                str(vm_files.GUEST_INBOX / shared.name),
                timeout_seconds=_LONG_SECONDS,
            )
        except OSError as error:
            msg = f"Could not copy {str(file)!r} for the VM: {error}"
            raise domain.MacError(msg) from error
        finally:
            shared.unlink(missing_ok=True)

    def write_settings(
        self, vm: str, app: str, settings: Mapping[str, cost.Setting]
    ) -> None:
        self._scripts.run(vm, "write_settings.sh", app, *_setting_arguments(settings))

    def measure_usage(self, vm: str, pid: int, seconds: int) -> cost.Usage:
        completed = self._scripts.run(
            vm,
            "measure_cost.py",
            str(pid),
            str(seconds),
            timeout_seconds=seconds + _QUICK_SECONDS,
        )
        return _USAGE.validate_json(completed.stdout)

    def click(self, vm: str, click: domain.Click) -> None:
        self._scripts.run(
            vm,
            "use_pointer.js",
            "click",
            str(click.at.x),
            str(click.at.y),
            click.button,
            str(click.times),
        )

    def drag(self, vm: str, drag: domain.Drag) -> None:
        points = (drag.start.x, drag.start.y, drag.end.x, drag.end.y)
        self._scripts.run(
            vm, "use_pointer.js", "drag", *map(str, points), str(drag.seconds)
        )

    def read_screen(self, vm: str) -> domain.Screen:
        completed = self._scripts.run(vm, "list_windows.js")
        return _SCREEN.validate_json(completed.stdout)

    def _new_shared_file(self, vm: str, suffix: str) -> pathlib.Path:
        # The VM may keep seeing the old content of a file whose name comes back.
        return self._files.inbox(vm) / f"{uuid.uuid4().hex}{suffix}"

    def _pack(self, source: pathlib.Path, archive: pathlib.Path) -> None:
        argv = [_MACOS_TAR, "-C", str(source.parent), "-cf", str(archive), source.name]
        # Extended attributes would turn into ._ files, which break the signature.
        env = {**os.environ, "COPYFILE_DISABLE": "1"}
        try:
            completed = commands.run(argv, timeout_seconds=_LONG_SECONDS, env=env)
        except commands.CommandError as error:
            raise domain.MacError(str(error)) from error
        if completed.returncode != 0:
            msg = f"Could not pack {source.name!r}: {commands.failure_text(completed)}"
            raise domain.MacError(msg)

    def _save(
        self,
        vm: str,
        output: pathlib.Path,
        script: str,
        *args: str,
        timeout_seconds: float = _QUICK_SECONDS,
    ) -> None:
        output_files.require_folder(output)
        partial = output.with_name(f".{output.name}.{os.getpid()}.partial")
        try:
            with partial.open("wb") as file:
                self._scripts.run(
                    vm, script, *args, stdout=file, timeout_seconds=timeout_seconds
                )
            partial.replace(output)
        except OSError as error:
            msg = f"Could not write {str(output)!r}: {error}"
            raise domain.MacError(msg) from error
        finally:
            partial.unlink(missing_ok=True)
