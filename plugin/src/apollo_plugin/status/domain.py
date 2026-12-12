from __future__ import annotations

import dataclasses
from typing import TYPE_CHECKING, Protocol

from apollo_plugin.relay import domain as relay_domain

if TYPE_CHECKING:
    import datetime as dt

    from apollo_plugin import config as plugin_config
    from apollo_plugin.credentials import domain as credentials_domain


@dataclasses.dataclass(frozen=True)
class ApolloStatusReport:
    configured: bool
    relay_url: str | None
    mailbox_id: str | None
    public_key_fingerprint: str | None
    connection_state: relay_domain.ConnectionState
    gateway_running: bool
    active_sessions: int
    paired_device_count: int
    connected_at: dt.datetime | None = None
    last_error: str | None = None


class SecretsBundleLoader(Protocol):
    def load_bundle(self) -> credentials_domain.SecretsBundle | None: ...


class StatusService:
    def __init__(
        self,
        runtime_config: plugin_config.PluginRuntimeConfig,
        secrets_loader: SecretsBundleLoader,
        status_reader: relay_domain.StatusReader,
    ) -> None:
        self._runtime_config = runtime_config
        self._secrets_loader = secrets_loader
        self._status_reader = status_reader

    def collect_status(self) -> ApolloStatusReport:
        bundle = self._secrets_loader.load_bundle()
        snapshot, gateway_running = self._status_reader.read_status()
        return build_status_report(
            self._runtime_config,
            bundle,
            snapshot,
            gateway_running=gateway_running,
        )


def build_status_report(
    runtime_config: plugin_config.PluginRuntimeConfig,
    secrets_bundle: credentials_domain.SecretsBundle | None,
    relay_snapshot: relay_domain.RelayStatusSnapshot | None,
    *,
    gateway_running: bool,
) -> ApolloStatusReport:
    mailbox_id = (
        secrets_bundle.keypair.mailbox_id if secrets_bundle is not None else None
    )
    fingerprint = (
        secrets_bundle.keypair.fingerprint if secrets_bundle is not None else None
    )
    paired_count = len(secrets_bundle.devices) if secrets_bundle is not None else 0

    relay_url = runtime_config.relay_url
    if relay_url is None and relay_snapshot is not None:
        relay_url = relay_snapshot.relay_url
    if mailbox_id is None and relay_snapshot is not None:
        mailbox_id = relay_snapshot.mailbox_id

    if relay_snapshot is None:
        return ApolloStatusReport(
            configured=relay_url is not None,
            relay_url=relay_url,
            mailbox_id=mailbox_id,
            public_key_fingerprint=fingerprint,
            connection_state=relay_domain.ConnectionState.DISCONNECTED,
            gateway_running=False,
            active_sessions=0,
            paired_device_count=paired_count,
        )

    return ApolloStatusReport(
        configured=relay_url is not None,
        relay_url=relay_url,
        mailbox_id=mailbox_id,
        public_key_fingerprint=fingerprint,
        connection_state=relay_snapshot.state,
        gateway_running=gateway_running,
        active_sessions=relay_snapshot.active_sessions,
        paired_device_count=paired_count,
        connected_at=relay_snapshot.connected_at,
        last_error=relay_snapshot.last_error,
    )
