from __future__ import annotations

import dataclasses
import datetime as dt
import json
import os
from typing import TYPE_CHECKING, Any

from apollo_plugin.relay import domain
from apollo_plugin.shared import atomic_file

if TYPE_CHECKING:
    import pathlib
    from collections.abc import Callable

STATUS_SCHEMA_VERSION = 1


class _InvalidStatusPayloadError(ValueError):
    pass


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
        encoded = json.dumps(_encode_snapshot(snapshot), indent=2, sort_keys=True)
        atomic_file.write_text_atomic(
            self._path,
            encoded + "\n",
        )

    def read_status(self) -> tuple[domain.RelayStatusSnapshot | None, bool]:
        if not self._path.exists():
            return None, False
        try:
            raw_payload = json.loads(self._path.read_text(encoding="utf-8"))
            snapshot = _decode_snapshot(raw_payload)
        except (OSError, json.JSONDecodeError, _InvalidStatusPayloadError):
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


def _encode_snapshot(snapshot: domain.RelayStatusSnapshot) -> dict[str, Any]:
    return {
        "version": STATUS_SCHEMA_VERSION,
        "state": snapshot.state.value,
        "relay_url": snapshot.relay_url,
        "mailbox_id": snapshot.mailbox_id,
        "active_sessions": snapshot.active_sessions,
        "reconnect_attempts": snapshot.reconnect_attempts,
        "pid": snapshot.pid,
        "updated_at": snapshot.updated_at.isoformat(),
        "connected_at": (
            snapshot.connected_at.isoformat()
            if snapshot.connected_at is not None
            else None
        ),
        "last_error": snapshot.last_error,
    }


def _decode_snapshot(payload: object) -> domain.RelayStatusSnapshot:
    if not isinstance(payload, dict) or payload.get("version") != STATUS_SCHEMA_VERSION:
        raise _InvalidStatusPayloadError
    try:
        state = domain.ConnectionState(payload.get("state"))
    except ValueError as exc:
        raise _InvalidStatusPayloadError from exc

    return domain.RelayStatusSnapshot(
        state=state,
        relay_url=_require_str(payload, "relay_url"),
        mailbox_id=_require_str(payload, "mailbox_id"),
        active_sessions=_require_int(payload, "active_sessions"),
        reconnect_attempts=_require_int(payload, "reconnect_attempts"),
        pid=_require_int(payload, "pid"),
        updated_at=_require_timestamp(payload, "updated_at"),
        connected_at=_optional_timestamp(payload, "connected_at"),
        last_error=_optional_str(payload, "last_error"),
    )


def _require_str(payload: dict[str, Any], key: str) -> str:
    value = payload.get(key)
    if not isinstance(value, str):
        raise _InvalidStatusPayloadError
    return value


def _optional_str(payload: dict[str, Any], key: str) -> str | None:
    value = payload.get(key)
    if value is not None and not isinstance(value, str):
        raise _InvalidStatusPayloadError
    return value


def _require_int(payload: dict[str, Any], key: str) -> int:
    value = payload.get(key)
    if isinstance(value, bool) or not isinstance(value, int):
        raise _InvalidStatusPayloadError
    return value


def _require_timestamp(payload: dict[str, Any], key: str) -> dt.datetime:
    raw = _require_str(payload, key)
    try:
        return dt.datetime.fromisoformat(raw)
    except ValueError as exc:
        raise _InvalidStatusPayloadError from exc


def _optional_timestamp(payload: dict[str, Any], key: str) -> dt.datetime | None:
    raw = _optional_str(payload, key)
    if raw is None:
        return None
    try:
        return dt.datetime.fromisoformat(raw)
    except ValueError as exc:
        raise _InvalidStatusPayloadError from exc
