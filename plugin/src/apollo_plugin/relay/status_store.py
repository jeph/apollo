from __future__ import annotations

import dataclasses
import os
from typing import TYPE_CHECKING, Literal

import pydantic

from apollo_plugin.relay import domain
from apollo_plugin.shared import atomic_file

if TYPE_CHECKING:
    import pathlib
    from collections.abc import Callable


class _StatusFile(pydantic.BaseModel):
    model_config = pydantic.ConfigDict(strict=True)

    version: Literal[1] = 1
    state: domain.ConnectionState
    relay_url: str
    mailbox_id: str
    active_sessions: int
    pid: int
    connected_at: pydantic.AwareDatetime | None = None
    last_error: str | None = None

    def to_domain(self) -> domain.RelayStatusSnapshot:
        return domain.RelayStatusSnapshot(
            state=self.state,
            relay_url=self.relay_url,
            mailbox_id=self.mailbox_id,
            active_sessions=self.active_sessions,
            pid=self.pid,
            connected_at=self.connected_at,
            last_error=self.last_error,
        )


def is_process_alive(pid: int) -> bool:
    if pid <= 0:
        return False
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return False
    except PermissionError:
        return True
    return True


class FileStatusStore:
    def __init__(
        self,
        path: pathlib.Path,
        *,
        is_pid_alive: Callable[[int], bool] = is_process_alive,
    ) -> None:
        self._path = path
        self._is_pid_alive = is_pid_alive

    def write_status(self, snapshot: domain.RelayStatusSnapshot) -> None:
        status = _StatusFile.model_validate(snapshot, from_attributes=True)
        atomic_file.write_text_atomic(
            self._path, status.model_dump_json(indent=2) + "\n"
        )

    def read_status(self) -> tuple[domain.RelayStatusSnapshot | None, bool]:
        try:
            snapshot = _StatusFile.model_validate_json(
                self._path.read_text(encoding="utf-8")
            ).to_domain()
        except (OSError, pydantic.ValidationError):
            return None, False

        alive = self._is_pid_alive(snapshot.pid)
        if not alive and snapshot.state != domain.ConnectionState.DISCONNECTED:
            stale = dataclasses.replace(
                snapshot,
                state=domain.ConnectionState.DISCONNECTED,
                active_sessions=0,
                connected_at=None,
            )
            return stale, False
        return snapshot, alive
