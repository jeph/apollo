"""Behaves like `tart` for VMs that are folders, with room for two running ones."""

from __future__ import annotations

import fcntl
import json
import os
import pathlib
import shutil
import signal
import sys
import time


def _fail(text: str) -> None:
    sys.stderr.write(f"{text}\n")
    raise SystemExit(1)


def _hold_lock(path: pathlib.Path) -> bool:
    descriptor = os.open(path, os.O_CREAT | os.O_RDWR)
    try:
        fcntl.flock(descriptor, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        os.close(descriptor)
        return False
    os.ftruncate(descriptor, 0)
    os.write(descriptor, str(os.getpid()).encode())
    return True


def _run(home: pathlib.Path, vm: pathlib.Path, options: list[str]) -> None:
    if not any(_hold_lock(home / slot) for slot in ("slot-1", "slot-2")):
        _fail("The number of VMs exceeds the system limit")
    (vm / "starting").touch()
    if "--no-audio" not in options:
        (vm / "shares-the-microphone").touch()
    time.sleep(0.3)
    (vm / "starting").unlink()
    (vm / "pid").write_text(str(os.getpid()))
    while vm.is_dir():
        time.sleep(0.05)


def _stop(vm: pathlib.Path) -> None:
    pid_file = vm / "pid"
    if not pid_file.exists():
        _fail(f'VM "{vm.name}" is not running')
    pid = int(pid_file.read_text())
    pid_file.unlink()
    os.kill(pid, signal.SIGKILL)


def main() -> None:
    home = pathlib.Path(__file__).parent
    action, *names = sys.argv[1:]
    name = names[-1] if action in {"run", "clone"} else names[0]
    vm = home / "vms" / name
    if action == "clone":
        vm.mkdir(parents=True)
        return
    if not vm.is_dir():
        _fail(f'the specified VM "{name}" does not exist')
    match action:
        case "run":
            _run(home, vm, names[:-1])
        case "set":
            pass
        case "get":
            sys.stdout.write(json.dumps({"Running": (vm / "pid").exists()}))
        case "stop":
            _stop(vm)
        case "delete" if (vm / "starting").exists():
            _fail(f'VM "{name}" is running')
        case "delete":
            shutil.rmtree(vm)


if __name__ == "__main__":
    main()
