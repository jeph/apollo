from __future__ import annotations

import contextlib
import fcntl
import os
import signal
import subprocess
import time
from typing import IO, TYPE_CHECKING

import pydantic

from apollo_dev import commands
from apollo_dev.mac import domain

if TYPE_CHECKING:
    import pathlib
    from collections.abc import Generator
    from types import FrameType

    from apollo_dev.mac import vm_files

BASE_IMAGE = "ghcr.io/cirruslabs/macos-golden-gate-base:latest"
# 1024x768 points with two pixels each, whatever display the host has.
_DISPLAY = "2048x1536px@144"
_TOO_MANY_VMS = "exceeds the system limit"
_NO_SUCH_VM = "does not exist"
_STOP_SIGNALS = (signal.SIGINT, signal.SIGTERM, signal.SIGHUP)
_LOG_LINES = 15
_QUICK_SECONDS = 60.0
_DOWNLOAD_SECONDS = 3600.0
_END_LAUNCH_SECONDS = 120.0
_REMOVE_SECONDS = 20.0
_POLL_SECONDS = 0.5


class _VmDto(pydantic.BaseModel):
    running: bool = pydantic.Field(alias="Running")


class TartLaunch:
    def __init__(self, process: subprocess.Popen[bytes], log: pathlib.Path) -> None:
        self._process = process
        self._log = log

    def state(self) -> domain.LaunchState:
        if self._process.poll() is None:
            return domain.LaunchState.RUNNING
        if _TOO_MANY_VMS in self.log():
            return domain.LaunchState.REFUSED
        return domain.LaunchState.STOPPED

    def log(self) -> str:
        try:
            text = self._log.read_text(errors="replace")
        except FileNotFoundError:
            return "it was deleted meanwhile"
        return "\n".join(text.splitlines()[-_LOG_LINES:])


def _try_lock(lock: IO[str]) -> bool:
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        return False
    return True


@contextlib.contextmanager
def _cancelled_by_signals() -> Generator[None]:
    def cancel(signal_number: int, _: FrameType | None) -> None:
        for other in _STOP_SIGNALS:
            signal.signal(other, signal.SIG_IGN)
        raise KeyboardInterrupt(signal.Signals(signal_number).name)

    earlier = {number: signal.getsignal(number) for number in _STOP_SIGNALS}
    for number, handler in earlier.items():
        if handler is not signal.SIG_IGN:
            signal.signal(number, cancel)
    try:
        yield
    except KeyboardInterrupt as error:
        msg = f"Stopped by {error}. Nothing of the VM is left."
        raise domain.MacError(msg) from error
    finally:
        for number, handler in earlier.items():
            signal.signal(number, handler)


@contextlib.contextmanager
def _signals_delayed() -> Generator[None]:
    earlier = signal.pthread_sigmask(signal.SIG_BLOCK, _STOP_SIGNALS)
    try:
        yield
    finally:
        signal.pthread_sigmask(signal.SIG_SETMASK, earlier)


class TartMachines:
    def __init__(self, tart: str, files: vm_files.VmFiles) -> None:
        self._tart = tart
        self._files = files

    @contextlib.contextmanager
    def reserve(self, vm: str) -> Generator[None]:
        with self._files.lock(vm).open("w") as lock:
            if not _try_lock(lock):
                msg = f"Another command is starting or deleting {vm!r} right now."
                raise domain.MacError(msg)
            with _cancelled_by_signals():
                yield

    def state(self, vm: str) -> domain.VmState:
        completed = self._run("get", vm, "--format", "json")
        if completed.returncode == 0:
            is_running = _VmDto.model_validate_json(completed.stdout).running
            return domain.VmState.RUNNING if is_running else domain.VmState.STOPPED
        failure = commands.failure_text(completed)
        if _NO_SUCH_VM in failure:
            return domain.VmState.MISSING
        msg = f"tart get failed for {vm!r}: {failure}"
        raise domain.MacError(msg)

    def address(self, vm: str) -> str:
        completed = self._run("ip", vm)
        if completed.returncode != 0:
            msg = f"tart ip failed for {vm!r}: {commands.failure_text(completed)}"
            raise domain.MacError(msg)
        return completed.stdout.decode().strip()

    def clone(self, vm: str) -> None:
        completed = self._run(
            "clone", BASE_IMAGE, vm, timeout_seconds=_DOWNLOAD_SECONDS
        )
        if completed.returncode != 0:
            msg = f"tart clone failed: {commands.failure_text(completed)}"
            raise domain.MacError(msg)
        resized = self._run("set", vm, "--display", _DISPLAY)
        if resized.returncode != 0:
            msg = f"tart set failed: {commands.failure_text(resized)}"
            raise domain.MacError(msg)

    def launch(self, vm: str) -> TartLaunch:
        log = self._files.log(vm)
        argv = [
            self._tart,
            "run",
            "--no-graphics",
            "--no-clipboard",
            "--no-audio",
            self._files.share_option(vm),
            vm,
        ]
        with log.open("wb") as output:
            process = subprocess.Popen(  # noqa: S603 -- argv is built above, without a shell
                argv,
                stdin=subprocess.DEVNULL,
                stdout=output,
                stderr=output,
                start_new_session=True,
            )
        return TartLaunch(process, log)

    def remove(self, vm: str) -> None:
        with _signals_delayed():
            deadline = time.monotonic() + _REMOVE_SECONDS
            failure = self._try_remove(vm)
            # Tart can't stop a VM that it has only just begun to start.
            while failure is not None and time.monotonic() < deadline:
                time.sleep(_POLL_SECONDS)
                failure = self._try_remove(vm)
            if failure is not None:
                msg = f"Could not delete {vm!r}: {failure}"
                raise domain.MacError(msg)
            self._files.remove(vm)

    def remove_and_end_launch(self, vm: str) -> None:
        deadline = time.monotonic() + _END_LAUNCH_SECONDS
        with self._files.lock(vm).open("w") as lock:
            while not _try_lock(lock):
                if time.monotonic() >= deadline:
                    msg = f"The 'mac up' that is starting {vm!r} would not end."
                    raise domain.MacError(msg)
                # Losing its VM makes the other command give up.
                with contextlib.suppress(domain.MacError):
                    self.remove(vm)
                time.sleep(_POLL_SECONDS)
            self.remove(vm)

    def _try_remove(self, vm: str) -> str | None:
        self._run("stop", vm, "--timeout", "1")
        deleted = self._run("delete", vm)
        if self.state(vm) is domain.VmState.MISSING:
            return None
        return commands.failure_text(deleted)

    def _run(
        self, *args: str, timeout_seconds: float = _QUICK_SECONDS
    ) -> subprocess.CompletedProcess[bytes]:
        # Tart would otherwise delete other projects' cached images to make room.
        env = {**os.environ, "TART_NO_AUTO_PRUNE": "1"}
        try:
            return commands.run(
                [self._tart, *args], timeout_seconds=timeout_seconds, env=env
            )
        except commands.CommandError as error:
            raise domain.MacError(str(error)) from error
