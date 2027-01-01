from __future__ import annotations

import contextlib
import fcntl
import os
import signal
import socket
import subprocess
import time
from typing import TYPE_CHECKING

import pydantic

from apollo_dev import commands
from apollo_dev.device import domain, processes
from apollo_dev.stack import domain as stack_domain

if TYPE_CHECKING:
    import pathlib
    from collections.abc import Generator

    from apollo_dev.device import android_sdk

HOST_SEEN_FROM_EMULATOR = "10.0.2.2"
_CONSOLE_PORTS = range(5554, 5682, 2)
_GRPC_OFFSET = 3000
_HARDWARE_PROFILE = "pixel_9"
_MEMORY_MB = 4096
_STATE_FILE = "apollo-dev.json"
_LOG_FILE = "apollo-dev.log"
_LOCK_FILE = "apollo-dev.lock"
_LOG_LINES = 15
_COMMAND_TIMEOUT_SECONDS = 120.0
_STOP_TIMEOUT_SECONDS = 20.0
_STOP_POLL_SECONDS = 0.2


class _StateDto(pydantic.BaseModel):
    pid: int
    console_port: int
    grpc_port: int


def is_free(port: int) -> bool:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as probe:
        try:
            probe.bind((stack_domain.LOOPBACK, port))
        except OSError:
            return False
    return True


def pick_console_port(claimed: frozenset[int]) -> int:
    for port in _CONSOLE_PORTS:
        needed = (port, port + 1, port + _GRPC_OFFSET)
        if port not in claimed and all(is_free(candidate) for candidate in needed):
            return port
    msg = "Every emulator port is taken. Remove devices you no longer need."
    raise domain.DeviceError(msg)


class LocalEmulators:
    def __init__(self, sdk: android_sdk.AndroidSdk) -> None:
        self._sdk = sdk

    def find(self, avd: str) -> domain.Emulator | None:
        try:
            raw_state = (self._folder(avd) / _STATE_FILE).read_bytes()
        except FileNotFoundError:
            return None
        state = _StateDto.model_validate_json(raw_state)
        listed = processes.run(
            ["ps", "-ww", "-o", "args=", "-p", str(state.pid)],
            timeout_seconds=_COMMAND_TIMEOUT_SECONDS,
        )
        expected = f"-avd {avd} -port {state.console_port} "
        if expected not in listed.stdout.decode(errors="replace"):
            return None
        return domain.Emulator(avd, state.pid, state.console_port, state.grpc_port)

    def start(self, avd: str, android: str) -> domain.Emulator:
        with self._locked():
            running = self.find(avd)
            if running is not None:
                return running
            if not self._folder(avd).is_dir():
                self._create(avd, android)
            port = pick_console_port(self._claimed_ports())
            pid = self._spawn(avd, port)
            state = _StateDto(pid=pid, console_port=port, grpc_port=port + _GRPC_OFFSET)
            (self._folder(avd) / _STATE_FILE).write_text(state.model_dump_json())
            return domain.Emulator(avd, pid, port, state.grpc_port)

    def remove(self, avd: str) -> None:
        running = self.find(avd)
        if running is not None:
            self._stop(running)
        if self._folder(avd).is_dir():
            self._run_avdmanager("delete", "avd", "-n", avd)

    def recent_log(self, avd: str) -> str:
        log = (self._folder(avd) / _LOG_FILE).read_text(errors="replace")
        return "\n".join(log.splitlines()[-_LOG_LINES:])

    def _folder(self, avd: str) -> pathlib.Path:
        return self._sdk.avd_home / f"{avd}.avd"

    @contextlib.contextmanager
    def _locked(self) -> Generator[None]:
        self._sdk.avd_home.mkdir(parents=True, exist_ok=True)
        with (self._sdk.avd_home / _LOCK_FILE).open("w") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            yield

    def _claimed_ports(self) -> frozenset[int]:
        states = self._sdk.avd_home.glob(f"{domain.AVD_PREFIX}*.avd/{_STATE_FILE}")
        emulators = (self.find(state.parent.stem) for state in states)
        return frozenset(
            emulator.console_port for emulator in emulators if emulator is not None
        )

    def _create(self, avd: str, android: str) -> None:
        self._run_avdmanager(
            "create",
            "avd",
            "-n",
            avd,
            "-k",
            self._sdk.system_image(android),
            "-d",
            _HARDWARE_PROFILE,
        )

    def _run_avdmanager(self, *args: str) -> None:
        if self._sdk.java_home is None:
            msg = "avdmanager needs Java. Set JAVA_HOME to a JDK 21 folder."
            raise domain.DeviceError(msg)
        completed = processes.run(
            [self._sdk.avdmanager, *args],
            timeout_seconds=_COMMAND_TIMEOUT_SECONDS,
            env={
                **os.environ,
                "JAVA_HOME": self._sdk.java_home,
                "ANDROID_AVD_HOME": str(self._sdk.avd_home),
            },
        )
        if completed.returncode != 0:
            msg = f"avdmanager {args[0]} failed: {commands.failure_text(completed)}"
            raise domain.DeviceError(msg)

    def _spawn(self, avd: str, port: int) -> int:
        argv = [
            self._sdk.emulator,
            "-avd",
            avd,
            "-port",
            str(port),
            "-grpc",
            str(port + _GRPC_OFFSET),
            "-grpc-use-token",
            "-memory",
            str(_MEMORY_MB),
            "-gpu",
            "host",
            "-no-window",
            "-no-audio",
            "-no-boot-anim",
            "-no-snapshot",
        ]
        with (self._folder(avd) / _LOG_FILE).open("wb") as log:
            return subprocess.Popen(  # noqa: S603 -- argv is built above, without a shell
                argv,
                stdin=subprocess.DEVNULL,
                stdout=log,
                stderr=log,
                env={**os.environ, "ANDROID_AVD_HOME": str(self._sdk.avd_home)},
                start_new_session=True,
            ).pid

    def _stop(self, emulator: domain.Emulator) -> None:
        for request in (signal.SIGTERM, signal.SIGKILL):
            with contextlib.suppress(ProcessLookupError):
                os.kill(emulator.pid, request)
            if self._has_stopped_in_time(emulator):
                self._sdk.running_file(emulator.pid).unlink(missing_ok=True)
                return
        msg = f"The emulator {emulator.avd!r} (pid {emulator.pid}) would not stop."
        raise domain.DeviceError(msg)

    def _has_stopped_in_time(self, emulator: domain.Emulator) -> bool:
        deadline = time.monotonic() + _STOP_TIMEOUT_SECONDS
        while self.find(emulator.avd) is not None:
            if time.monotonic() >= deadline:
                return False
            time.sleep(_STOP_POLL_SECONDS)
        return True
