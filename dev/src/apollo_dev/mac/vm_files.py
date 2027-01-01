from __future__ import annotations

import pathlib
import shutil

_SHARE_NAME = "apollo-dev"
GUEST_INBOX = pathlib.PurePosixPath("/Volumes/My Shared Files") / _SHARE_NAME


class VmFiles:
    def __init__(self, root: pathlib.Path) -> None:
        self._root = root

    def lock(self, vm: str) -> pathlib.Path:
        return self._in_root(f"{vm}.lock")

    def log(self, vm: str) -> pathlib.Path:
        return self._in_root(f"{vm}.log")

    def inbox(self, vm: str) -> pathlib.Path:
        inbox = self._in_root(f"{vm}.inbox")
        inbox.mkdir(exist_ok=True)
        return inbox

    def bridge_plan(self, vm: str) -> pathlib.Path:
        return self._in_root(f"{vm}.bridge.json")

    def bridge_log(self, vm: str) -> pathlib.Path:
        return self._in_root(f"{vm}.bridge.log")

    def share_option(self, vm: str) -> str:
        return f"--dir={_SHARE_NAME}:{self.inbox(vm)}:ro"

    def remove(self, vm: str) -> None:
        for file in (self.log(vm), self.bridge_plan(vm), self.bridge_log(vm)):
            file.unlink(missing_ok=True)
        shutil.rmtree(self._in_root(f"{vm}.inbox"), ignore_errors=True)

    def _in_root(self, name: str) -> pathlib.Path:
        self._root.mkdir(parents=True, exist_ok=True)
        return self._root / name
