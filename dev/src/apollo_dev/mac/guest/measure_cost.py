"""Runs inside the VM. Measures what a running app costs, and changes nothing.

<process ID> <seconds>
"""
# ruff: noqa: INP001 -- the VM gets this file alone

from __future__ import annotations

import ctypes
import dataclasses
import json
import re
import subprocess
import sys
import time

_MINUTE = 60
_USAGE_VERSION = 4
_USAGE_FIELDS = 64
_KEEPS_AWAKE = re.compile(
    r"^\s+pid (?P<pid>\d+)\(.*?\): \[\w+\] \S+ "
    r"(?P<kind>(?:Prevent|No)\w*Sleep\w*) named: \"(?P<name>.*)\""
)
_ON_BEHALF = re.compile(r"^\s+Created for PID: (?P<pid>\d+)\.")


@dataclasses.dataclass(frozen=True)
class _Usage:
    processor_seconds: float
    wake_ups: int
    memory_bytes: int


class _Timebase(ctypes.Structure):
    _fields_ = (("numerator", ctypes.c_uint32), ("denominator", ctypes.c_uint32))


def processor_seconds(clock: str) -> float:
    """Read the time as `ps` prints it, such as 1:02:03.45 or 2:03.45."""
    seconds = 0.0
    for part in clock.strip().split(":"):
        seconds = seconds * 60 + float(part)
    return seconds


def keeping_awake(assertions: str, pid: int) -> list[str]:
    """Name what keeps the Mac awake for a process, also what macOS holds for it."""
    found = []
    last = None
    for line in assertions.splitlines():
        if (match := _KEEPS_AWAKE.match(line)) is not None:
            last = f"{match['kind']}: {match['name']}"
            if int(match["pid"]) == pid:
                found.append(last)
        elif (match := _ON_BEHALF.match(line)) is not None:
            if last is not None and int(match["pid"]) == pid:
                found.append(last)
        elif line.lstrip().startswith("pid "):
            last = None
    return found


def uses_sound(held: list[str]) -> bool:
    """Tell whether an app records or plays, as it does all through a call."""
    return any(": com.apple.audio." in name for name in held)


def _held(pid: int) -> list[str]:
    return keeping_awake(_run("/usr/bin/pmset", "-g", "assertions"), pid)


def _usage(pid: int) -> _Usage:
    system = ctypes.CDLL(None)
    values = (ctypes.c_uint64 * _USAGE_FIELDS)()
    if system.proc_pid_rusage(pid, _USAGE_VERSION, values) != 0:
        sys.exit("The app is not running any more.")
    _, _, user, kernel, idle_wake_ups, wake_ups, _, _, _, memory = values[:10]
    timebase = _Timebase()
    system.mach_timebase_info(ctypes.byref(timebase))
    ticks = (user + kernel) * timebase.numerator / timebase.denominator
    return _Usage(ticks / 1e9, idle_wake_ups + wake_ups, memory)


def _run(*argv: str) -> str:
    return subprocess.run(  # noqa: S603 -- argv is built below, without a shell
        argv, check=True, capture_output=True, text=True
    ).stdout


def _window_server_seconds() -> float:
    pid = _run("/usr/bin/pgrep", "-x", "WindowServer").strip()
    return processor_seconds(_run("/bin/ps", "-o", "time=", "-p", pid))


def main() -> None:
    pid, seconds = map(int, sys.argv[1:])
    held_before = _held(pid)
    started = time.monotonic()
    before, server_before = _usage(pid), _window_server_seconds()
    time.sleep(seconds)
    after, server_after = _usage(pid), _window_server_seconds()
    minutes = (time.monotonic() - started) / _MINUTE
    used = after.processor_seconds - before.processor_seconds
    held_after = _held(pid)
    cost = {
        "processor_ms_per_minute": used * 1000 / minutes,
        "window_server_ms_per_minute": (server_after - server_before) * 1000 / minutes,
        "wake_ups_per_minute": (after.wake_ups - before.wake_ups) / minutes,
        "memory_mb": after.memory_bytes / 1e6,
        "keeps_awake": sorted({*held_before, *held_after}),
        "uses_sound": uses_sound(held_before) and uses_sound(held_after),
    }
    sys.stdout.write(json.dumps(cost))


if __name__ == "__main__":
    main()
