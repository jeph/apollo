from __future__ import annotations

import argparse
import datetime as dt
import io
import json
import stat
from typing import TYPE_CHECKING

import pytest

from apollo_plugin import cli as apollo_cli
from apollo_plugin.credentials import crypto_adapter, file_store
from apollo_plugin.credentials import domain as credentials_domain
from apollo_plugin.pairing import cli_adapter as pairing_cli
from apollo_plugin.pairing import domain as pairing_domain
from apollo_plugin.pairing import file_store as pairing_file_store
from apollo_plugin.pairing import qr_adapter
from apollo_plugin.relay import domain as relay_domain
from apollo_plugin.status import domain as status_domain

if TYPE_CHECKING:
    import pathlib

UTC = dt.UTC


class _StubStatusReporter:
    def collect_status(self) -> status_domain.ApolloStatusReport:
        return status_domain.ApolloStatusReport(
            configured=True,
            relay_url="wss://relay.example.com",
            mailbox_id="mb-1",
            public_key_fingerprint="0123456789abcdef",
            connection_state=relay_domain.ConnectionState.CONNECTED,
            gateway_running=True,
            active_sessions=0,
            paired_device_count=0,
        )


def _make_file_backed_pairing_service(
    tmp_path: pathlib.Path,
    *,
    now: dt.datetime,
    relay_url: str | None = "wss://relay.example.com",
) -> tuple[
    pairing_domain.PairingService,
    credentials_domain.SecretsService,
    pathlib.Path,
]:
    key_generator = crypto_adapter.X25519KeyPairGenerator()
    secrets_repo = file_store.FileSecretsRepository(
        tmp_path / "secrets.json",
        key_generator,
    )
    secrets_service = credentials_domain.SecretsService(
        repository=secrets_repo,
        key_generator=key_generator,
        clock=lambda: now,
    )
    token_path = tmp_path / "pairing_token.json"
    token_store = pairing_file_store.FilePairingTokenStore(token_path)
    service = pairing_domain.PairingService(
        secrets_service=secrets_service,
        token_store=token_store,
        clock=lambda: now,
        random_bytes=pairing_file_store.SecretsRandomBytesGenerator(),
        relay_resolver=lambda: (
            None if relay_url is None else relay_domain.RelayConfig(relay_url)
        ),
    )
    return service, secrets_service, token_path


class TestFilePairingTokenStore:
    def test_should_save_load_and_atomically_consume_with_restricted_permissions(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        token_path = tmp_path / "restricted" / "pairing_token.json"
        store = pairing_file_store.FilePairingTokenStore(token_path)
        created = dt.datetime(2026, 12, 11, 16, 0, tzinfo=UTC)
        token = pairing_domain.PairingToken(
            challenge_id="chal-123",
            pairing_secret=bytes([0x5E] * 32),
            created_at=created,
            expires_at=created + dt.timedelta(minutes=5),
        )

        store.save(token)

        assert stat.S_IMODE(token_path.parent.stat().st_mode) == 0o700
        assert stat.S_IMODE(token_path.stat().st_mode) == 0o600
        assert store.load() == token

        consumed = store.consume("chal-123", created + dt.timedelta(seconds=30))
        assert consumed == token
        assert not token_path.exists()
        assert store.load() is None
        assert store.consume("chal-123", created + dt.timedelta(seconds=31)) is None

    def test_should_preserve_newer_token_when_consuming_stale_token_id(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        token_path = tmp_path / "pairing_token.json"
        store = pairing_file_store.FilePairingTokenStore(token_path)
        created = dt.datetime(2026, 12, 11, 16, 0, tzinfo=UTC)
        newer = pairing_domain.PairingToken(
            challenge_id="chal-new",
            pairing_secret=bytes([0x6F] * 32),
            created_at=created,
            expires_at=created + dt.timedelta(minutes=5),
        )
        store.save(newer)

        assert store.consume("chal-old", created + dt.timedelta(seconds=5)) is None
        assert store.load() == newer

    def test_should_clean_up_expired_token_on_consume(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        token_path = tmp_path / "pairing_token.json"
        store = pairing_file_store.FilePairingTokenStore(token_path)
        created = dt.datetime(2026, 12, 11, 16, 0, tzinfo=UTC)
        expired = pairing_domain.PairingToken(
            challenge_id="chal-exp",
            pairing_secret=bytes([0x7A] * 32),
            created_at=created,
            expires_at=created + dt.timedelta(minutes=5),
        )
        store.save(expired)

        result = store.consume("chal-exp", created + dt.timedelta(minutes=5))
        assert result is None
        assert not token_path.exists()

    def test_should_raise_store_error_on_corrupted_token_file(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        token_path = tmp_path / "pairing_token.json"
        token_path.write_text("{not valid json", encoding="utf-8")
        store = pairing_file_store.FilePairingTokenStore(token_path)

        with pytest.raises(pairing_domain.PairingTokenStoreError):
            store.load()


class TestQrcodeTerminalRenderer:
    def test_should_render_compact_terminal_qr_fitting_standard_80_column_width(
        self,
    ) -> None:
        keypair = crypto_adapter.X25519KeyPairGenerator().generate()
        code = pairing_domain.PairingPayload(
            version=pairing_domain.PAIRING_CODE_VERSION,
            relay_url="wss://relay.example.com",
            mailbox_id=keypair.mailbox_id,
            public_key=keypair.public_key,
            pairing_secret=bytes([0x42] * 32),
            challenge_id="AAECAwQFBgcICQoLDA0ODw",
        ).encode_code()

        rendered = qr_adapter.QrcodeTerminalRenderer().render_terminal(code)
        lines = rendered.splitlines()

        assert len(lines) >= 20
        assert max(len(line) for line in lines) <= 80


class TestPairingCli:
    def test_should_print_qr_and_copy_paste_code_for_apollo_pair(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        now = dt.datetime(2026, 12, 11, 16, 0, tzinfo=UTC)
        service, _, token_path = _make_file_backed_pairing_service(tmp_path, now=now)
        stdout = io.StringIO()
        stderr = io.StringIO()
        parser = argparse.ArgumentParser(prog="hermes apollo")
        apollo_cli.configure_apollo_parser(
            parser,
            status_reporter_factory=_StubStatusReporter,
            pairing_controller_factory=lambda: service,
            qr_renderer=qr_adapter.QrcodeTerminalRenderer(),
            streams=pairing_cli.CliStreams(stdout=stdout, stderr=stderr),
        )

        args = parser.parse_args(["pair", "--ttl", "120"])
        exit_code = args.func(args)

        assert exit_code == 0
        assert stderr.getvalue() == ""
        assert token_path.exists()
        rendered = stdout.getvalue()
        assert "apollo://pair?" in rendered
        assert "Expires in 2 minutes" in rendered
        code_line = next(
            line for line in rendered.splitlines() if line.startswith("apollo://pair?")
        )
        decoded = pairing_domain.PairingPayload.decode_code(code_line)
        assert decoded.relay_url == "wss://relay.example.com"

    def test_should_emit_json_for_apollo_pair_json_flag(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        now = dt.datetime(2026, 12, 11, 16, 0, tzinfo=UTC)
        service, _, _ = _make_file_backed_pairing_service(tmp_path, now=now)
        stdout = io.StringIO()
        parser = argparse.ArgumentParser(prog="hermes apollo")
        apollo_cli.configure_apollo_parser(
            parser,
            status_reporter_factory=_StubStatusReporter,
            pairing_controller_factory=lambda: service,
            qr_renderer=qr_adapter.QrcodeTerminalRenderer(),
            streams=pairing_cli.CliStreams(stdout=stdout),
        )

        args = parser.parse_args(["pair", "--json"])
        assert args.func(args) == 0
        payload = json.loads(stdout.getvalue())
        assert payload["relay_url"] == "wss://relay.example.com"
        assert payload["ttl_seconds"] == pairing_domain.DEFAULT_PAIRING_TTL_SECONDS
        assert pairing_domain.PairingPayload.decode_code(payload["pairing_code"])

    def test_should_return_error_exit_code_when_pair_run_without_relay_url(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        now = dt.datetime(2026, 12, 11, 16, 0, tzinfo=UTC)
        service, _, _ = _make_file_backed_pairing_service(
            tmp_path,
            now=now,
            relay_url=None,
        )
        stdout = io.StringIO()
        stderr = io.StringIO()
        parser = argparse.ArgumentParser(prog="hermes apollo")
        apollo_cli.configure_apollo_parser(
            parser,
            status_reporter_factory=_StubStatusReporter,
            pairing_controller_factory=lambda: service,
            qr_renderer=qr_adapter.QrcodeTerminalRenderer(),
            streams=pairing_cli.CliStreams(stdout=stdout, stderr=stderr),
        )

        args = parser.parse_args(["pair"])
        assert args.func(args) == 1
        assert stdout.getvalue() == ""
        assert "not configured" in stderr.getvalue()

    def test_should_list_and_revoke_devices_via_cli_subcommands(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        now = dt.datetime(2026, 12, 11, 16, 0, tzinfo=UTC)
        service, secrets_service, _ = _make_file_backed_pairing_service(
            tmp_path,
            now=now,
        )

        empty_out = io.StringIO()
        parser = argparse.ArgumentParser(prog="hermes apollo")
        apollo_cli.configure_apollo_parser(
            parser,
            status_reporter_factory=_StubStatusReporter,
            pairing_controller_factory=lambda: service,
            qr_renderer=qr_adapter.QrcodeTerminalRenderer(),
            streams=pairing_cli.CliStreams(stdout=empty_out),
        )
        empty_args = parser.parse_args(["devices"])
        assert empty_args.func(empty_args) == 0
        assert "No paired devices" in empty_out.getvalue()

        secrets_service.add_device(
            credentials_domain.PairedDevice(
                device_id="dev-iphone",
                name="Jeph's iPhone 📱",
                shared_secret=bytes([0x11] * 32),
                preview_key=bytes([0x22] * 32),
                paired_at=now,
                last_seen_at=now + dt.timedelta(minutes=3),
            ),
        )

        list_out = io.StringIO()
        list_parser = argparse.ArgumentParser(prog="hermes apollo")
        apollo_cli.configure_apollo_parser(
            list_parser,
            status_reporter_factory=_StubStatusReporter,
            pairing_controller_factory=lambda: service,
            qr_renderer=qr_adapter.QrcodeTerminalRenderer(),
            streams=pairing_cli.CliStreams(stdout=list_out),
        )
        list_args = list_parser.parse_args(["devices", "--json"])
        assert list_args.func(list_args) == 0
        assert json.loads(list_out.getvalue()) == {
            "devices": [
                {
                    "device_id": "dev-iphone",
                    "name": "Jeph's iPhone 📱",
                    "paired_at": "2026-12-11T16:00:00+00:00",
                    "last_seen_at": "2026-12-11T16:03:00+00:00",
                }
            ]
        }

        revoke_out = io.StringIO()
        revoke_err = io.StringIO()
        revoke_parser = argparse.ArgumentParser(prog="hermes apollo")
        apollo_cli.configure_apollo_parser(
            revoke_parser,
            status_reporter_factory=_StubStatusReporter,
            pairing_controller_factory=lambda: service,
            qr_renderer=qr_adapter.QrcodeTerminalRenderer(),
            streams=pairing_cli.CliStreams(stdout=revoke_out, stderr=revoke_err),
        )
        revoke_args = revoke_parser.parse_args(["revoke", "Jeph's iPhone 📱"])
        assert revoke_args.func(revoke_args) == 0
        assert "Revoked" in revoke_out.getvalue()
        assert service.list_devices() == ()

        missing_args = revoke_parser.parse_args(["revoke", "Jeph's iPhone 📱"])
        assert missing_args.func(missing_args) == 1
        assert "no paired device matching" in revoke_err.getvalue()
