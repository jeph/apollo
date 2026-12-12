from __future__ import annotations

import base64
import dataclasses
import datetime as dt
import json
import re
import stat
from typing import TYPE_CHECKING

import pytest

from apollo_plugin.credentials import crypto_adapter, domain, file_store

if TYPE_CHECKING:
    import pathlib

UTC = dt.UTC
_REGISTRATION = "registration-one"
URL_SAFE_IDENTIFIER_RE = re.compile(r"^[A-Za-z0-9_-]{1,128}$")


class InMemorySecretsRepository:
    def __init__(self) -> None:
        self.bundle: domain.SecretsBundle | None = None
        self.save_count = 0

    def load(self) -> domain.SecretsBundle | None:
        return self.bundle

    def save(self, bundle: domain.SecretsBundle) -> None:
        self.bundle = bundle
        self.save_count += 1


def make_device(
    device_id: str = "dev-iphone-1",
    name: str = "Jeph's iPhone",
    paired_at: dt.datetime | None = None,
) -> domain.PairedDevice:
    return domain.PairedDevice(
        device_id=device_id,
        name=name,
        shared_secret=bytes([0x11] * 32),
        preview_key=bytes([0x22] * 32),
        paired_at=paired_at or dt.datetime(2026, 12, 11, 12, 0, tzinfo=UTC),
    )


def make_service(
    clock_time: dt.datetime | None = None,
) -> tuple[domain.SecretsService, InMemorySecretsRepository]:
    repo = InMemorySecretsRepository()
    generator = crypto_adapter.X25519KeyPairGenerator()
    fixed_time = clock_time or dt.datetime(2026, 12, 11, 12, 0, tzinfo=UTC)
    service = domain.SecretsService(repo, generator, clock=lambda: fixed_time)
    return service, repo


class TestMailboxIdDerivation:
    def test_should_derive_deterministic_url_safe_mailbox_id_from_public_key(
        self,
    ) -> None:
        public_key = bytes(range(32))

        first = domain.derive_mailbox_id(public_key)
        second = domain.derive_mailbox_id(public_key)
        different = domain.derive_mailbox_id(bytes([0xFF] * 32))

        assert first == second
        assert first != different
        assert URL_SAFE_IDENTIFIER_RE.match(first) is not None

    def test_should_reject_invalid_public_key_length(self) -> None:
        with pytest.raises(domain.InvalidKeyLengthError):
            domain.derive_mailbox_id(b"too-short")


class TestX25519KeyPairGenerator:
    def test_should_generate_valid_unique_x25519_keypairs(self) -> None:
        generator = crypto_adapter.X25519KeyPairGenerator()

        first = generator.generate()
        second = generator.generate()

        assert first != second
        assert len(first.private_key) == 32
        assert len(first.public_key) == 32
        assert generator.derive_public_key(first.private_key) == first.public_key


class TestSecretsService:
    def test_should_generate_and_persist_identity_only_once(self) -> None:
        service, repo = make_service()

        first = service.ensure_identity()
        second = service.ensure_identity()

        assert first == second
        assert repo.save_count == 1

    def test_should_add_and_lookup_paired_device(self) -> None:
        service, _ = make_service()
        device = make_device(device_id="dev-1", name="Work iPhone 📱")

        service.add_device(device)

        assert service.get_device("dev-1") == device
        assert service.list_devices() == (device,)

    def test_should_update_last_seen_timestamp_for_paired_device(self) -> None:
        touched_time = dt.datetime(2026, 12, 11, 15, 30, tzinfo=UTC)
        service, _ = make_service(clock_time=touched_time)
        device = make_device(device_id="dev-touch")
        service.add_device(device)

        assert service.touch_device_last_seen("dev-touch") is True
        updated = service.get_device("dev-touch")
        assert updated is not None
        assert updated.last_seen_at == touched_time

    def test_should_revoke_existing_device_and_return_false_when_absent(self) -> None:
        service, _ = make_service()
        service.add_device(make_device(device_id="dev-revoke"))

        assert service.revoke_device("dev-revoke") is True
        assert service.revoke_device("dev-revoke") is False
        assert service.list_devices() == ()

    def test_should_accept_a_repeated_token_without_rewriting_secrets(self) -> None:
        service, repo = make_service()
        device = make_device()
        service.add_device(device)
        service.set_push_token(device.device_id, _REGISTRATION)
        saved = repo.save_count

        accepted = service.set_push_token(device.device_id, _REGISTRATION)

        assert accepted
        assert service.list_devices() == (
            dataclasses.replace(device, push_token=_REGISTRATION),
        )
        assert _REGISTRATION not in repr(service.list_devices())
        assert repo.save_count == saved

    def test_should_move_a_token_without_disturbing_other_registrations(self) -> None:
        service, _ = make_service()
        first = make_device("first")
        second = make_device("second")
        third = make_device("third")
        shared_registration = "shared"
        unrelated_registration = "unrelated"
        service.add_device(first)
        service.add_device(second)
        service.add_device(third)
        service.set_push_token("first", shared_registration)
        service.set_push_token("second", "old")
        service.set_push_token("third", unrelated_registration)

        accepted = service.set_push_token("second", shared_registration)
        service.clear_dead_token("first", shared_registration)

        assert accepted
        assert service.list_devices() == (
            first,
            dataclasses.replace(second, push_token=shared_registration),
            dataclasses.replace(third, push_token=unrelated_registration),
        )

    def test_should_keep_a_rotated_token_on_a_late_failure(self) -> None:
        service, _ = make_service()
        device = make_device()
        service.add_device(device)
        replacement = "rotated"
        service.set_push_token(device.device_id, "old")
        service.set_push_token(device.device_id, replacement)

        service.clear_dead_token(device.device_id, "old")

        assert service.get_device(device.device_id) == dataclasses.replace(
            device, push_token=replacement
        )

    def test_should_remove_a_dead_token_without_revoking_the_device(self) -> None:
        service, _ = make_service()
        device = make_device()
        service.add_device(device)
        service.set_push_token(device.device_id, "expired")

        service.clear_dead_token(device.device_id, "expired")

        assert service.list_devices() == (device,)

    def test_should_reject_duplicate_device_id(self) -> None:
        service, _ = make_service()
        device = make_device(device_id="dev-dup")

        service.add_device(device)
        with pytest.raises(domain.DuplicateDeviceError):
            service.add_device(device)


class TestFileSecretsRepository:
    def test_should_persist_and_reload_bundle_with_owner_only_permissions(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        secrets_path = tmp_path / "apollo" / "secrets.json"
        generator = crypto_adapter.X25519KeyPairGenerator()
        repo = file_store.FileSecretsRepository(secrets_path, generator)
        keypair = generator.generate()
        device = domain.PairedDevice(
            device_id="dev-unicode",
            name="Café Pixel 9 🚀",
            shared_secret=bytes([0xAA] * 32),
            preview_key=bytes([0xBB] * 32),
            paired_at=dt.datetime(2026, 12, 11, 10, 0, tzinfo=UTC),
            last_seen_at=dt.datetime(2026, 12, 11, 11, 0, tzinfo=UTC),
            push_token=_REGISTRATION,
        )
        expected = domain.SecretsBundle(keypair=keypair, devices=(device,))

        repo.save(expected)
        actual = repo.load()

        assert actual == expected
        mode = stat.S_IMODE(secrets_path.stat().st_mode)
        assert mode == 0o600

    def test_should_load_older_devices_and_allow_push_opt_out(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        path = tmp_path / "secrets.json"
        generator = crypto_adapter.X25519KeyPairGenerator()
        repo = file_store.FileSecretsRepository(path, generator)
        device = make_device()
        original = domain.SecretsBundle(keypair=generator.generate(), devices=(device,))
        repo.save(original)
        raw = json.loads(path.read_text(encoding="utf-8"))
        del raw["devices"][0]["push_token"]
        path.write_text(json.dumps(raw), encoding="utf-8")
        service = domain.SecretsService(
            repo, generator, dt.datetime.now, lock=repo.lock
        )

        assert service.load_bundle() == original
        assert service.set_push_token(device.device_id, "registered")
        assert service.set_push_token(device.device_id, None)
        assert repo.load() == original

    def test_should_refuse_a_revoked_device_without_stealing_another_token(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        path = tmp_path / "secrets.json"
        generator = crypto_adapter.X25519KeyPairGenerator()
        repo = file_store.FileSecretsRepository(path, generator)
        service = domain.SecretsService(
            repo, generator, dt.datetime.now, lock=repo.lock
        )
        active = make_device("active")
        current = "current"
        service.add_device(active)
        service.add_device(make_device("revoked"))
        service.set_push_token("active", current)
        service.set_push_token("revoked", "discarded")
        service.revoke_device("revoked")

        accepted = service.set_push_token("revoked", current)
        service.clear_dead_token("revoked", "discarded")

        assert not accepted
        assert service.list_devices() == (
            dataclasses.replace(active, push_token=current),
        )
        assert "discarded" not in path.read_text(encoding="utf-8")

    def test_should_return_none_when_secrets_file_does_not_exist(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        repo = file_store.FileSecretsRepository(
            tmp_path / "missing.json",
            crypto_adapter.X25519KeyPairGenerator(),
        )

        assert repo.load() is None

    def test_should_reject_mismatched_public_and_private_keys(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        secrets_path = tmp_path / "secrets.json"
        generator = crypto_adapter.X25519KeyPairGenerator()
        repo = file_store.FileSecretsRepository(secrets_path, generator)
        first = generator.generate()
        second = generator.generate()
        repo.save(domain.SecretsBundle(keypair=first))

        raw = json.loads(secrets_path.read_text(encoding="utf-8"))
        raw["keypair"]["public_key"] = base64.urlsafe_b64encode(
            second.public_key
        ).decode("ascii")
        secrets_path.write_text(json.dumps(raw), encoding="utf-8")

        with pytest.raises(domain.CorruptedSecretsStoreError):
            repo.load()

    def test_should_reject_corrupted_json_secrets_file(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        secrets_path = tmp_path / "secrets.json"
        secrets_path.write_text("{broken json", encoding="utf-8")
        repo = file_store.FileSecretsRepository(
            secrets_path,
            crypto_adapter.X25519KeyPairGenerator(),
        )

        with pytest.raises(domain.CorruptedSecretsStoreError):
            repo.load()
