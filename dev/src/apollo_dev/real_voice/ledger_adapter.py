from __future__ import annotations

import fcntl
from typing import TYPE_CHECKING

from apollo_dev.real_voice import schemas

if TYPE_CHECKING:
    import pathlib
    from collections.abc import Callable

    from apollo_dev.real_voice import pilot_sessions


class FilePilotLedger:
    def __init__(self, path: pathlib.Path) -> None:
        self._path = path

    def change(
        self,
        change: Callable[[pilot_sessions.PilotSessions], pilot_sessions.PilotSessions],
    ) -> None:
        self._path.parent.mkdir(parents=True, exist_ok=True)
        with self._path.with_suffix(".lock").open("w") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            changed = schemas.format_ledger(change(self._read()))
            draft = self._path.with_suffix(".draft")
            draft.write_text(changed, encoding="utf-8")
            draft.replace(self._path)

    def _read(self) -> pilot_sessions.PilotSessions:
        try:
            text = self._path.read_text(encoding="utf-8")
        except FileNotFoundError:
            return ()
        return schemas.parse_ledger(text)
