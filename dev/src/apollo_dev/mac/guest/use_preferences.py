"""Runs inside the VM. Reads or changes the preferences of an app that is not running.

names <app>, or write <app> <JSON>, in which null forgets one.
"""
# ruff: noqa: INP001 -- the VM gets this file alone

from __future__ import annotations

import json
import pathlib
import plistlib
import subprocess
import sys

_KINDS = {bool: "-bool", int: "-int", str: "-string"}


def _defaults(*words: str | pathlib.Path) -> bytes:
    # macOS keeps preferences in memory, so changing their file would do nothing.
    return subprocess.run(  # noqa: S603 -- the words are built below, without a shell
        ["/usr/bin/defaults", *words], check=False, stdout=subprocess.PIPE
    ).stdout


def _is_vm() -> bool:
    asked = ["/usr/sbin/sysctl", "-n", "kern.hv_vmm_present"]
    answer = subprocess.run(asked, check=True, stdout=subprocess.PIPE)  # noqa: S603 -- a constant command
    return answer.stdout.strip() == b"1"


def main() -> None:
    if not _is_vm():
        sys.exit("This only runs inside a VM.")
    action, app, *more = sys.argv[1:]
    info = pathlib.Path("/Applications") / app / "Contents/Info.plist"
    name = plistlib.loads(info.read_bytes())["CFBundleIdentifier"]
    container = pathlib.Path.home() / "Library/Containers" / name
    store = container / "Data/Library/Preferences" / name
    if action == "names":
        sys.stdout.write(
            json.dumps(list(plistlib.loads(_defaults("export", store, "-"))))
        )
        return
    for key, value in json.loads(more[0]).items():
        if value is None:
            _defaults("delete", store, key)
        else:
            _defaults(
                "write",
                store,
                key,
                _KINDS[type(value)],
                str(value).lower() if isinstance(value, bool) else str(value),
            )


if __name__ == "__main__":
    main()
