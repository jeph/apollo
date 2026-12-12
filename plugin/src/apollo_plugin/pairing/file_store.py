from __future__ import annotations

import datetime as dt
import json
import secrets
from typing import TYPE_CHECKING, Any

from apollo_plugin.pairing import domain
from apollo_plugin.shared import atomic_file, base64url

if TYPE_CHECKING:
    import pathlib

PAIRING_TOKEN_SCHEMA_VERSION = 1
_LOCK_SUFFIX = ".lock"


class SecretsRandomBytesGenerator:
    def token_bytes(self, nbytes: int) -> bytes:
        return secrets.token_bytes(nbytes)


class FilePairingTokenStore:
    def __init__(self, path: pathlib.Path) -> None:
        self._path = path
        self._lock_path = path.parent / f".{path.name}{_LOCK_SUFFIX}"

    def save(self, token: domain.PairingToken) -> None:
        encoded = json.dumps(_encode_token(token), indent=2, sort_keys=True)
        with atomic_file.file_lock(self._lock_path):
            atomic_file.write_text_atomic(
                self._path,
                encoded + "\n",
                dir_mode=atomic_file.PRIVATE_DIR_MODE,
                file_mode=atomic_file.PRIVATE_FILE_MODE,
                fsync_file=True,
            )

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
        if not self._path.exists():
            return None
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
            raw_text = self._path.read_text(encoding="utf-8")
            payload = json.loads(raw_text)
        except (OSError, json.JSONDecodeError) as exc:
            msg = f"failed to read pairing token file '{self._path}': {exc}"
            raise domain.PairingTokenStoreError(msg) from exc
        return _decode_token(payload)


def _encode_token(token: domain.PairingToken) -> dict[str, Any]:
    return {
        "version": PAIRING_TOKEN_SCHEMA_VERSION,
        "challenge_id": token.challenge_id,
        "pairing_secret": base64url.encode_padded(token.pairing_secret),
        "created_at": token.created_at.isoformat(),
        "expires_at": token.expires_at.isoformat(),
    }


def _decode_token(payload: object) -> domain.PairingToken:
    if not isinstance(payload, dict):
        msg = "pairing token payload must be a JSON object"
        raise domain.PairingTokenStoreError(msg)
    version = payload.get("version")
    if version != PAIRING_TOKEN_SCHEMA_VERSION:
        msg = f"unsupported pairing token schema version: {version!r}"
        raise domain.PairingTokenStoreError(msg)

    challenge_id = _require_str(payload, "challenge_id")
    raw_secret = _require_str(payload, "pairing_secret")
    created_at = _require_timestamp(payload, "created_at")
    expires_at = _require_timestamp(payload, "expires_at")
    try:
        pairing_secret = base64url.decode(raw_secret)
        return domain.PairingToken(
            challenge_id=challenge_id,
            pairing_secret=pairing_secret,
            created_at=created_at,
            expires_at=expires_at,
        )
    except ValueError as exc:
        msg = f"invalid pairing token fields: {exc}"
        raise domain.PairingTokenStoreError(msg) from exc


def _require_str(payload: dict[str, Any], key: str) -> str:
    value = payload.get(key)
    if not isinstance(value, str):
        msg = f"pairing token field '{key}' must be a string"
        raise domain.PairingTokenStoreError(msg)
    return value


def _require_timestamp(payload: dict[str, Any], key: str) -> dt.datetime:
    raw = _require_str(payload, key)
    try:
        parsed = dt.datetime.fromisoformat(raw)
    except ValueError as exc:
        msg = f"pairing token field '{key}' is not a valid ISO timestamp: {exc}"
        raise domain.PairingTokenStoreError(msg) from exc
    if parsed.tzinfo is None:
        msg = f"pairing token field '{key}' must be timezone-aware"
        raise domain.PairingTokenStoreError(msg)
    return parsed
