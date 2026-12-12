from __future__ import annotations

import datetime as dt
import json
import os
import threading
from typing import TYPE_CHECKING, Any

from apollo_plugin.credentials import domain
from apollo_plugin.shared import atomic_file, base64url

if TYPE_CHECKING:
    import contextlib
    import pathlib

SECRETS_SCHEMA_VERSION = 1
DIR_MODE = atomic_file.PRIVATE_DIR_MODE
FILE_MODE = atomic_file.PRIVATE_FILE_MODE


def _revision(info: os.stat_result) -> tuple[int, ...]:
    return info.st_dev, info.st_ino, info.st_ctime_ns, info.st_mtime_ns, info.st_size


class FileSecretsRepository:
    def __init__(
        self,
        path: pathlib.Path,
        key_generator: domain.KeyPairGenerator,
    ) -> None:
        self._path = path
        self._lock_path = path.with_name(f".{path.name}.lock")
        self._key_generator = key_generator
        self._cache_lock = threading.Lock()
        self._cache: tuple[tuple[int, ...], domain.SecretsBundle] | None = None

    def lock(self) -> contextlib.AbstractContextManager[None]:
        return atomic_file.file_lock(self._lock_path)

    def load(self) -> domain.SecretsBundle | None:
        try:
            revision = _revision(self._path.stat())
            with self._cache_lock:
                if self._cache is not None and self._cache[0] == revision:
                    return self._cache[1]
            with self._path.open(encoding="utf-8") as source:
                revision = _revision(os.fstat(source.fileno()))
                payload = json.load(source)
        except FileNotFoundError:
            return None
        except (OSError, UnicodeDecodeError, json.JSONDecodeError) as exc:
            msg = f"failed to read secrets file '{self._path}': {exc}"
            raise domain.CorruptedSecretsStoreError(msg) from exc
        bundle = self._decode_bundle(payload)
        with self._cache_lock:
            self._cache = revision, bundle
        return bundle

    def save(self, bundle: domain.SecretsBundle) -> None:
        encoded = json.dumps(self._encode_bundle(bundle), indent=2, sort_keys=True)
        atomic_file.write_text_atomic(
            self._path,
            encoded + "\n",
            dir_mode=DIR_MODE,
            file_mode=FILE_MODE,
            fsync_file=True,
        )

    def _encode_bundle(self, bundle: domain.SecretsBundle) -> dict[str, Any]:
        return {
            "version": SECRETS_SCHEMA_VERSION,
            "keypair": {
                "private_key": _encode_bytes(bundle.keypair.private_key),
                "public_key": _encode_bytes(bundle.keypair.public_key),
            },
            "devices": [
                {
                    "device_id": device.device_id,
                    "name": device.name,
                    "shared_secret": _encode_bytes(device.shared_secret),
                    "preview_key": _encode_bytes(device.preview_key),
                    "push_grant": device.push_grant,
                    "push_destination": device.push_destination,
                    "paired_at": device.paired_at.isoformat(),
                    "last_seen_at": (
                        device.last_seen_at.isoformat()
                        if device.last_seen_at is not None
                        else None
                    ),
                }
                for device in bundle.devices
            ],
        }

    def _decode_bundle(self, payload: object) -> domain.SecretsBundle:
        root = _require_dict(payload, "secrets root")
        version = root.get("version")
        if version != SECRETS_SCHEMA_VERSION:
            msg = f"unsupported secrets schema version: {version!r}"
            raise domain.CorruptedSecretsStoreError(msg)
        keypair = self._decode_keypair(root.get("keypair"))
        records = root.get("devices")
        if not isinstance(records, list):
            msg = "devices must be a list"
            raise domain.CorruptedSecretsStoreError(msg)
        devices = tuple(_decode_device(item) for item in records)
        return domain.SecretsBundle(
            keypair=keypair,
            devices=devices,
            needs_rewrite=any("push_token" in item for item in records),
        )

    def _decode_keypair(self, raw_keypair: object) -> domain.KeyPair:
        keypair_dict = _require_dict(raw_keypair, "keypair")
        private_key = _decode_bytes(
            _require_str(keypair_dict.get("private_key"), "keypair.private_key"),
            "keypair.private_key",
        )
        public_key = _decode_bytes(
            _require_str(keypair_dict.get("public_key"), "keypair.public_key"),
            "keypair.public_key",
        )
        try:
            derived_public = self._key_generator.derive_public_key(private_key)
        except ValueError as exc:
            msg = f"invalid stored private_key: {exc}"
            raise domain.CorruptedSecretsStoreError(msg) from exc
        if derived_public != public_key:
            msg = "stored public_key does not match private_key"
            raise domain.CorruptedSecretsStoreError(msg)
        return domain.KeyPair(private_key=private_key, public_key=public_key)


def _decode_device(item: object) -> domain.PairedDevice:
    record = _require_dict(item, "device entry")
    device_id = _require_str(record.get("device_id"), "device.device_id")
    name = _require_str(record.get("name"), "device.name")
    shared_secret = _decode_bytes(
        _require_str(record.get("shared_secret"), "device.shared_secret"),
        "device.shared_secret",
    )
    preview_key = _decode_bytes(
        _require_str(record.get("preview_key"), "device.preview_key"),
        "device.preview_key",
    )
    paired_at = _decode_timestamp(
        _require_str(record.get("paired_at"), "device.paired_at"),
        "device.paired_at",
    )
    last_seen_at = _decode_optional_timestamp(
        record.get("last_seen_at"),
        "device.last_seen_at",
    )
    push_grant = record.get("push_grant")
    if push_grant is not None:
        push_grant = _require_str(push_grant, "device.push_grant")
    destination = record.get("push_destination")
    if destination is not None:
        destination = _require_str(destination, "device.push_destination")
    try:
        return domain.PairedDevice(
            device_id=device_id,
            name=name,
            shared_secret=shared_secret,
            preview_key=preview_key,
            paired_at=paired_at,
            last_seen_at=last_seen_at,
            push_grant=push_grant,
            push_destination=destination,
        )
    except ValueError as exc:
        msg = f"invalid device record '{device_id}': {exc}"
        raise domain.CorruptedSecretsStoreError(msg) from exc


def _decode_optional_timestamp(
    value: object,
    field_name: str,
) -> dt.datetime | None:
    if value is None:
        return None
    return _decode_timestamp(_require_str(value, field_name), field_name)


def _require_dict(value: object, field_name: str) -> dict[str, Any]:
    if not isinstance(value, dict):
        msg = f"{field_name} must be an object"
        raise domain.CorruptedSecretsStoreError(msg)
    return value


def _require_str(value: object, field_name: str) -> str:
    if not isinstance(value, str):
        msg = f"{field_name} must be a string"
        raise domain.CorruptedSecretsStoreError(msg)
    return value


def _encode_bytes(raw: bytes) -> str:
    return base64url.encode_padded(raw)


def _decode_bytes(raw: str, field_name: str) -> bytes:
    try:
        return base64url.decode(raw)
    except ValueError as exc:
        msg = f"{field_name} is not valid base64url: {exc}"
        raise domain.CorruptedSecretsStoreError(msg) from exc


def _decode_timestamp(raw: str, field_name: str) -> dt.datetime:
    try:
        parsed = dt.datetime.fromisoformat(raw)
    except ValueError as exc:
        msg = f"{field_name} is not a valid ISO-8601 timestamp: {exc}"
        raise domain.CorruptedSecretsStoreError(msg) from exc
    if parsed.tzinfo is None:
        return parsed.replace(tzinfo=dt.UTC)
    return parsed
