from __future__ import annotations

import asyncio
import dataclasses
from typing import TYPE_CHECKING, Protocol

from apollo_plugin import config as plugin_config
from apollo_plugin.relay import domain as relay_domain

if TYPE_CHECKING:
    from collections.abc import Callable

    from apollo_plugin.credentials import domain as credentials_domain

INITIAL_CONNECT_WAIT_SECONDS = 2.0


@dataclasses.dataclass(frozen=True)
class PluginMetadata:
    name: str
    version: str


@dataclasses.dataclass(frozen=True)
class RegistrationStatus:
    plugin_name: str
    version: str
    active: bool


class LifecycleRegistrar(Protocol):
    def register_unload_handler(self, callback: Callable[[], None]) -> None: ...


class PluginLifecycle:
    def __init__(self, metadata: PluginMetadata) -> None:
        self._metadata = metadata
        self._active = False

    def activate(self, registrar: LifecycleRegistrar) -> RegistrationStatus:
        registrar.register_unload_handler(self.deactivate)
        self._active = True
        return self.status()

    def deactivate(self) -> None:
        self._active = False

    def status(self) -> RegistrationStatus:
        return RegistrationStatus(
            plugin_name=self._metadata.name,
            version=self._metadata.version,
            active=self._active,
        )


class ApolloGatewaySession:
    def __init__(
        self,
        runtime_config: plugin_config.PluginRuntimeConfig,
        secrets_service: credentials_domain.SecretsService,
        transport_factory: Callable[
            [relay_domain.RelayConfig, credentials_domain.KeyPair],
            relay_domain.RelayTransport,
        ],
        runtime: relay_domain.RelayRuntime,
        *,
        session_handler: relay_domain.DataSessionHandler | None = None,
    ) -> None:
        self._runtime_config = runtime_config
        self._secrets_service = secrets_service
        self._transport_factory = transport_factory
        self._runtime = runtime
        self._session_handler = (
            session_handler
            if session_handler is not None
            else relay_domain.drain_data_session
        )
        self._relay_client: relay_domain.RelayClient | None = None

    @property
    def relay_client(self) -> relay_domain.RelayClient | None:
        return self._relay_client

    async def connect(
        self,
        relay_url_override: str | None = None,
        *,
        initial_wait_seconds: float = INITIAL_CONNECT_WAIT_SECONDS,
    ) -> bool:
        relay_config = (
            plugin_config.try_parse_relay_config(
                relay_url_override,
                allow_insecure_ws=self._runtime_config.allow_insecure_ws,
            )
            if relay_url_override is not None
            else self._runtime_config.relay_config
        )
        if relay_config is None:
            return False

        keypair = self._secrets_service.ensure_identity()
        client = relay_domain.RelayClient(
            config=relay_config,
            mailbox_id=keypair.mailbox_id,
            transport=self._transport_factory(relay_config, keypair),
            session_handler=self._session_handler,
            runtime=self._runtime,
        )
        self._relay_client = client
        client.start()
        try:
            await client.wait_connected(initial_wait_seconds)
        except asyncio.CancelledError:
            await self.disconnect()
            raise
        return True

    async def disconnect(self) -> None:
        client = self._relay_client
        self._relay_client = None
        if client is not None:
            await client.stop()
