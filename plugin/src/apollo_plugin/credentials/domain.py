from __future__ import annotations

import contextlib
import dataclasses
import enum
import hashlib
import hmac
from typing import TYPE_CHECKING, Protocol

from apollo_plugin.shared import base64url

if TYPE_CHECKING:
    import datetime as dt
    from collections.abc import Callable

KEY_BYTE_LENGTH = 32
MAILBOX_ID_DOMAIN_SEPARATOR = b"apollo-mailbox-v1:"
FINGERPRINT_HEX_LENGTH = 16


class KeyField(enum.StrEnum):
    PRIVATE_KEY = "private_key"
    PUBLIC_KEY = "public_key"
    DEVICE_PSK = "device_psk"
    PAIRING_PSK = "pairing_psk"
    PREVIEW_KEY = "preview_key"


class InvalidKeyLengthError(ValueError):
    def __init__(self, field: KeyField, actual: int) -> None:
        super().__init__(f"{field.value} must be {KEY_BYTE_LENGTH} bytes, got {actual}")


class InvalidDeviceRecordError(ValueError):
    pass


class DuplicateDeviceError(ValueError):
    def __init__(self, device_id: str) -> None:
        super().__init__(f"device '{device_id}' is already paired")


class CorruptedSecretsStoreError(ValueError):
    pass


def require_key_length(field: KeyField, value: bytes) -> None:
    if len(value) != KEY_BYTE_LENGTH:
        raise InvalidKeyLengthError(field, len(value))


def derive_mailbox_id(public_key: bytes) -> str:
    require_key_length(KeyField.PUBLIC_KEY, public_key)
    digest = hashlib.sha256(MAILBOX_ID_DOMAIN_SEPARATOR + public_key).digest()
    return base64url.encode_nopad(digest)


def public_key_fingerprint(public_key: bytes) -> str:
    require_key_length(KeyField.PUBLIC_KEY, public_key)
    return hashlib.sha256(public_key).hexdigest()[:FINGERPRINT_HEX_LENGTH]


@dataclasses.dataclass(frozen=True)
class KeyPair:
    private_key: bytes
    public_key: bytes

    def __post_init__(self) -> None:
        require_key_length(KeyField.PRIVATE_KEY, self.private_key)
        require_key_length(KeyField.PUBLIC_KEY, self.public_key)

    @property
    def mailbox_id(self) -> str:
        return derive_mailbox_id(self.public_key)

    @property
    def fingerprint(self) -> str:
        return public_key_fingerprint(self.public_key)


@dataclasses.dataclass(frozen=True)
class PairedDevice:
    device_id: str
    name: str
    shared_secret: bytes
    preview_key: bytes
    paired_at: dt.datetime
    last_seen_at: dt.datetime | None = None
    push_grant: str | None = dataclasses.field(default=None, repr=False)
    push_destination: str | None = dataclasses.field(default=None, repr=False)

    @property
    def pairing_id(self) -> bytes:
        return hashlib.sha256(self.shared_secret).digest()

    def __post_init__(self) -> None:
        if not self.device_id.strip():
            msg = "device_id must not be empty"
            raise InvalidDeviceRecordError(msg)
        if not self.name.strip():
            msg = "device name must not be empty"
            raise InvalidDeviceRecordError(msg)
        require_key_length(KeyField.DEVICE_PSK, self.shared_secret)
        require_key_length(KeyField.PREVIEW_KEY, self.preview_key)
        if self.paired_at.tzinfo is None:
            msg = "paired_at must be timezone-aware"
            raise InvalidDeviceRecordError(msg)
        if self.last_seen_at is not None and self.last_seen_at.tzinfo is None:
            msg = "last_seen_at must be timezone-aware"
            raise InvalidDeviceRecordError(msg)


@dataclasses.dataclass(frozen=True)
class SecretsBundle:
    keypair: KeyPair
    devices: tuple[PairedDevice, ...] = ()
    needs_rewrite: bool = dataclasses.field(default=False, repr=False, compare=False)


class KeyPairGenerator(Protocol):
    def generate(self) -> KeyPair: ...

    def derive_public_key(self, private_key: bytes) -> bytes: ...


class SecretsRepository(Protocol):
    def load(self) -> SecretsBundle | None: ...

    def save(self, bundle: SecretsBundle) -> None: ...


class SecretsService:
    def __init__(
        self,
        repository: SecretsRepository,
        key_generator: KeyPairGenerator,
        clock: Callable[[], dt.datetime],
        *,
        lock: Callable[
            [], contextlib.AbstractContextManager[None]
        ] = contextlib.nullcontext,
    ) -> None:
        self._repository = repository
        self._key_generator = key_generator
        self._clock = clock
        self._lock = lock

    def load_bundle(self) -> SecretsBundle | None:
        return self._repository.load()

    def ensure_identity(self) -> KeyPair:
        return self.ensure_bundle().keypair

    def ensure_bundle(self) -> SecretsBundle:
        with self._lock():
            return self._ensure_bundle_unlocked()

    def _ensure_bundle_unlocked(self) -> SecretsBundle:
        existing = self._repository.load()
        if existing is not None and not existing.needs_rewrite:
            return existing
        bundle = (
            SecretsBundle(keypair=self._key_generator.generate())
            if existing is None
            else dataclasses.replace(existing, needs_rewrite=False)
        )
        self._repository.save(bundle)
        return bundle

    def list_devices(self) -> tuple[PairedDevice, ...]:
        existing = self._repository.load()
        if existing is None:
            return ()
        return existing.devices

    def get_device(self, device_id: str) -> PairedDevice | None:
        found = self._find_device(device_id)
        if found is None:
            return None
        bundle, index = found
        return bundle.devices[index]

    def _find_device(self, device_id: str) -> tuple[SecretsBundle, int] | None:
        bundle = self._repository.load()
        if bundle is None:
            return None
        for index, device in enumerate(bundle.devices):
            if device.device_id == device_id:
                return bundle, index
        return None

    def add_device(self, device: PairedDevice) -> SecretsBundle:
        with self._lock():
            bundle = self._ensure_bundle_unlocked()
            if any(paired.device_id == device.device_id for paired in bundle.devices):
                raise DuplicateDeviceError(device.device_id)
            updated = dataclasses.replace(bundle, devices=(*bundle.devices, device))
            self._repository.save(updated)
            return updated

    def revoke_device(self, device_id: str) -> bool:
        with self._lock():
            existing = self._repository.load()
            if existing is None:
                return False
            remaining = tuple(
                device for device in existing.devices if device.device_id != device_id
            )
            if len(remaining) == len(existing.devices):
                return False
            self._repository.save(dataclasses.replace(existing, devices=remaining))
            return True

    def touch_device_last_seen(self, device_id: str) -> bool:
        with self._lock():
            found = self._find_device(device_id)
            if found is None:
                return False
            bundle, index = found
            devices = list(bundle.devices)
            devices[index] = dataclasses.replace(
                devices[index], last_seen_at=self._clock()
            )
            self._repository.save(dataclasses.replace(bundle, devices=tuple(devices)))
            return True

    def set_push_grant(self, device: PairedDevice, grant: str, fid: str) -> bool:
        return self._update_push_grant(device, grant=grant, fid=fid)

    def clear_push_grant(self, device: PairedDevice) -> bool:
        return self._update_push_grant(device, grant=None, fid=None)

    def _update_push_grant(
        self, device: PairedDevice, *, grant: str | None, fid: str | None
    ) -> bool:
        with self._lock():
            found = self._find_device(device.device_id)
            if found is None:
                return False
            bundle, index = found
            current = bundle.devices[index]
            if (
                not hmac.compare_digest(current.shared_secret, device.shared_secret)
                or current.push_grant != device.push_grant
            ):
                return False
            destination = (
                _push_destination(bundle.keypair, fid) if fid is not None else None
            )
            devices = list(bundle.devices)
            if grant is not None:
                _release_duplicate_grants(devices, index, grant, destination)
            devices[index] = dataclasses.replace(
                current, push_grant=grant, push_destination=destination
            )
            updated = tuple(devices)
            if bundle.devices != updated:
                self._repository.save(dataclasses.replace(bundle, devices=updated))
            return True


def _release_duplicate_grants(
    devices: list[PairedDevice], owner: int, grant: str, destination: str | None
) -> None:
    for index, device in enumerate(devices):
        if index == owner:
            continue
        if device.push_grant == grant or device.push_destination == destination:
            devices[index] = dataclasses.replace(
                device, push_grant=None, push_destination=None
            )


def _push_destination(keypair: KeyPair, fid: str) -> str:
    separated = b"apollo-plugin-push-destination-v1\n" + fid.encode("ascii")
    return base64url.encode_nopad(hmac.digest(keypair.private_key, separated, "sha256"))
