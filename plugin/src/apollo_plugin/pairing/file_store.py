from __future__ import annotations

from typing import TYPE_CHECKING, Literal

import pydantic

from apollo_plugin.pairing import domain
from apollo_plugin.shared import atomic_file

if TYPE_CHECKING:
    import datetime as dt
    import pathlib

_LOCK_SUFFIX = ".lock"


class _TokenFile(pydantic.BaseModel):
    model_config = pydantic.ConfigDict(
        strict=True,
        hide_input_in_errors=True,
        ser_json_bytes="base64",
        val_json_bytes="base64",
    )

    version: Literal[1]
    challenge_id: str
    pairing_secret: bytes
    expires_at: pydantic.AwareDatetime


class FilePairingTokenStore:
    def __init__(self, path: pathlib.Path) -> None:
        self._path = path
        self._lock_path = path.parent / f".{path.name}{_LOCK_SUFFIX}"

    def save(self, token: domain.PairingToken) -> None:
        encoded = _TokenFile(version=1, **vars(token)).model_dump_json(indent=2)
        with atomic_file.file_lock(self._lock_path):
            atomic_file.write_text_atomic(self._path, encoded + "\n", private=True)

    def load(self) -> domain.PairingToken | None:
        if not self._path.exists():
            return None
        with atomic_file.file_lock(self._lock_path):
            return self._read_unlocked()

    def consume(
        self,
        challenge_id: str,
        now: dt.datetime,
    ) -> domain.PairingToken | None:
        with atomic_file.file_lock(self._lock_path):
            token = self._read_unlocked()
            if token is None:
                return None
            if token.is_expired(now):
                self._path.unlink(missing_ok=True)
                return None
            if token.challenge_id != challenge_id:
                return None
            self._path.unlink(missing_ok=True)
            return token

    def _read_unlocked(self) -> domain.PairingToken | None:
        if not self._path.exists():
            return None
        try:
            stored = _TokenFile.model_validate_json(self._path.read_bytes())
            return domain.PairingToken(**stored.model_dump(exclude={"version"}))
        except (OSError, ValueError) as exc:
            msg = f"failed to read pairing token file '{self._path}': {exc}"
            raise domain.PairingTokenStoreError(msg) from exc
