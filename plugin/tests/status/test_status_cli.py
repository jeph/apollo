from __future__ import annotations

import argparse
import datetime as dt
import io
import json
from typing import TYPE_CHECKING

from apollo_plugin import config as plugin_config
from apollo_plugin.credentials import crypto_adapter
from apollo_plugin.credentials import domain as credentials_domain
from apollo_plugin.relay import domain as relay_domain
from apollo_plugin.status import cli_adapter
from apollo_plugin.status import domain as status_domain

if TYPE_CHECKING:
    import pathlib

UTC = dt.UTC


class StubStatusReporter:
    def __init__(self, report: status_domain.ApolloStatusReport) -> None:
        self._report = report

    def collect_status(self) -> status_domain.ApolloStatusReport:
        return self._report


class TestStatusDomain:
    def test_should_report_unconfigured_and_uninitialized_state(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        runtime_config = plugin_config.PluginRuntimeConfig(
            data_dir=tmp_path,
            raw_relay_url=None,
        )

        report = status_domain.build_status_report(
            runtime_config,
            secrets_bundle=None,
            relay_snapshot=None,
            gateway_running=False,
        )

        expected = status_domain.ApolloStatusReport(
            configured=False,
            relay_url=None,
            mailbox_id=None,
            public_key_fingerprint=None,
            connection_state=relay_domain.ConnectionState.DISCONNECTED,
            gateway_running=False,
            active_sessions=0,
            paired_device_count=0,
        )
        assert report == expected

    def test_should_report_connected_gateway_with_identity_and_devices(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        generator = crypto_adapter.X25519KeyPairGenerator()
        keypair = generator.generate()
        device = credentials_domain.PairedDevice(
            device_id="dev-1",
            name="iPhone",
            shared_secret=bytes([0x11] * 32),
            preview_key=bytes([0x22] * 32),
            paired_at=dt.datetime(2026, 12, 11, 10, 0, tzinfo=UTC),
            last_seen_at=dt.datetime(2026, 12, 11, 10, 0, tzinfo=UTC),
        )
        bundle = credentials_domain.SecretsBundle(keypair=keypair, devices=(device,))
        connected_at = dt.datetime(2026, 12, 11, 12, 0, tzinfo=UTC)
        snapshot = relay_domain.RelayStatusSnapshot(
            state=relay_domain.ConnectionState.CONNECTED,
            relay_url="wss://relay.example.com",
            mailbox_id=keypair.mailbox_id,
            active_sessions=2,
            reconnect_attempts=0,
            pid=42,
            updated_at=connected_at,
            connected_at=connected_at,
        )
        runtime_config = plugin_config.PluginRuntimeConfig(
            data_dir=tmp_path,
            raw_relay_url="wss://relay.example.com",
        )

        report = status_domain.build_status_report(
            runtime_config,
            secrets_bundle=bundle,
            relay_snapshot=snapshot,
            gateway_running=True,
        )

        assert report == status_domain.ApolloStatusReport(
            configured=True,
            relay_url="wss://relay.example.com",
            mailbox_id=keypair.mailbox_id,
            public_key_fingerprint=keypair.fingerprint,
            connection_state=relay_domain.ConnectionState.CONNECTED,
            gateway_running=True,
            active_sessions=2,
            paired_device_count=1,
            connected_at=connected_at,
            last_error=None,
        )


class TestStatusCli:
    def test_should_render_text_and_json_output_via_apollo_status_subcommand(
        self,
    ) -> None:
        connected_at = dt.datetime(2026, 12, 11, 12, 0, tzinfo=UTC)
        report = status_domain.ApolloStatusReport(
            configured=True,
            relay_url="ws://relay:8080",
            mailbox_id="mb-cli-test",
            public_key_fingerprint="0123456789abcdef",
            connection_state=relay_domain.ConnectionState.CONNECTED,
            gateway_running=True,
            active_sessions=1,
            paired_device_count=2,
            connected_at=connected_at,
        )
        text_output = io.StringIO()
        parser = argparse.ArgumentParser(prog="hermes apollo")
        subparsers = parser.add_subparsers(dest="apollo_command")
        cli_adapter.register_status_subcommand(
            subparsers,
            lambda: StubStatusReporter(report),
            output=text_output,
        )

        args = parser.parse_args(["status"])
        exit_code = args.func(args)
        assert exit_code == 0
        assert "Relay: ws://relay:8080" in text_output.getvalue()
        assert "Connection: connected" in text_output.getvalue()
        assert "Mailbox ID: mb-cli-test" in text_output.getvalue()
        assert "Paired devices: 2" in text_output.getvalue()

        json_output = io.StringIO()
        json_parser = argparse.ArgumentParser(prog="hermes apollo")
        json_subparsers = json_parser.add_subparsers(dest="apollo_command")
        cli_adapter.register_status_subcommand(
            json_subparsers,
            lambda: StubStatusReporter(report),
            output=json_output,
        )
        json_args = json_parser.parse_args(["status", "--json"])
        assert json_args.func(json_args) == 0
        assert json.loads(json_output.getvalue()) == {
            "configured": True,
            "relay_url": "ws://relay:8080",
            "mailbox_id": "mb-cli-test",
            "public_key_fingerprint": "0123456789abcdef",
            "connection_state": "connected",
            "gateway_running": True,
            "active_sessions": 1,
            "paired_device_count": 2,
            "connected_at": "2026-12-11T12:00:00+00:00",
            "last_error": None,
        }
