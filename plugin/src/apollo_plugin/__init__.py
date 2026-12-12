from __future__ import annotations

import asyncio
import datetime as dt
import os
from typing import TYPE_CHECKING

from apollo_plugin import config as plugin_config
from apollo_plugin.credentials import crypto_adapter, file_store
from apollo_plugin.credentials import domain as credentials_domain
from apollo_plugin.lifecycle import domain as lifecycle_domain
from apollo_plugin.lifecycle import hermes_adapter
from apollo_plugin.noise import noiseprotocol_adapter
from apollo_plugin.pairing import domain as pairing_domain
from apollo_plugin.pairing import file_store as pairing_file_store
from apollo_plugin.pairing import qr_adapter
from apollo_plugin.relay import domain as relay_domain
from apollo_plugin.relay import status_store, ws_adapter
from apollo_plugin.rpc import domain as rpc_domain
from apollo_plugin.rpc import jsonrpc_adapter, session_handler
from apollo_plugin.status import domain as status_domain

if TYPE_CHECKING:
    from collections.abc import Mapping

PLUGIN_METADATA = lifecycle_domain.PluginMetadata(
    name=plugin_config.PLUGIN_NAME,
    version=plugin_config.plugin_version(),
)


def _utc_now() -> dt.datetime:
    return dt.datetime.now(tz=dt.UTC)


def _compose_surfaces(
    env: Mapping[str, str],
) -> hermes_adapter.HermesSurfaces:
    runtime_config = plugin_config.resolve_runtime_config(
        env,
        hermes_adapter.default_hermes_home(),
    )
    key_generator = crypto_adapter.X25519KeyPairGenerator()
    secrets_repo = file_store.FileSecretsRepository(
        runtime_config.secrets_path,
        key_generator,
    )
    secrets_service = credentials_domain.SecretsService(
        repository=secrets_repo,
        key_generator=key_generator,
        clock=_utc_now,
    )
    file_status = status_store.FileStatusStore(runtime_config.status_path)
    pairing_token_store = pairing_file_store.FilePairingTokenStore(
        runtime_config.pairing_challenge_path,
    )
    random_bytes = pairing_file_store.SecretsRandomBytesGenerator()
    qr_renderer = qr_adapter.QrcodeTerminalRenderer()

    def _resolve_relay_url() -> str | None:
        if runtime_config.relay_url is not None:
            return runtime_config.relay_url
        snapshot, _ = file_status.read_status()
        if snapshot is not None:
            return snapshot.relay_url
        return None

    pairing_service = pairing_domain.PairingService(
        secrets_service=secrets_service,
        token_store=pairing_token_store,
        clock=_utc_now,
        random_bytes=random_bytes,
        relay_url_resolver=_resolve_relay_url,
    )
    connect_timeout = (
        runtime_config.relay_config.connect_timeout_seconds
        if runtime_config.relay_config is not None
        else relay_domain.DEFAULT_CONNECT_TIMEOUT_SECONDS
    )

    def _build_rpc_server(
        pair_handler: rpc_domain.PairHandler | None,
    ) -> rpc_domain.RpcSessionServer:
        rpc_service = rpc_domain.CoreRpcService(
            plugin_version=PLUGIN_METADATA.version,
            pair_handler=pair_handler,
        )
        return jsonrpc_adapter.JsonRpcNoiseServer(
            jsonrpc_adapter.build_rpc_methods(rpc_service),
        )

    def _build_session() -> lifecycle_domain.ApolloGatewaySession:
        transport = ws_adapter.WebsocketsRelayTransport(
            connect_timeout_seconds=connect_timeout,
        )
        runtime = relay_domain.RelayRuntime(
            status_sink=file_status,
            clock=_utc_now,
            sleep=asyncio.sleep,
            pid=os.getpid(),
        )
        handler = session_handler.NoiseRpcSessionHandler(
            secrets_provider=secrets_service,
            cipher_factory=noiseprotocol_adapter.NoiseProtocolCipherFactory(),
            rpc_server_factory=_build_rpc_server,
            pairing_challenge_provider=pairing_service,
        )
        return lifecycle_domain.ApolloGatewaySession(
            runtime_config=runtime_config,
            secrets_service=secrets_service,
            transport=transport,
            runtime=runtime,
            session_handler=handler,
        )

    def _build_status_reporter() -> status_domain.StatusService:
        return status_domain.StatusService(
            runtime_config=runtime_config,
            secrets_loader=secrets_service,
            status_reader=file_status,
        )

    return hermes_adapter.HermesSurfaces(
        runtime_config=runtime_config,
        session_factory=_build_session,
        status_reporter_factory=_build_status_reporter,
        pairing_controller_factory=lambda: pairing_service,
        qr_renderer=qr_renderer,
    )


def register(
    ctx: hermes_adapter.HermesPluginContext,
) -> lifecycle_domain.RegistrationStatus:
    lifecycle = lifecycle_domain.PluginLifecycle(PLUGIN_METADATA)
    registrar = hermes_adapter.HermesLifecycleAdapter(ctx)
    status = lifecycle.activate(registrar)
    surfaces = _compose_surfaces(os.environ)
    hermes_adapter.register_hermes_surfaces(ctx, surfaces)
    return status
