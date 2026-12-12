from __future__ import annotations

import logging
from typing import TYPE_CHECKING, Protocol

from apollo_plugin.noise import domain as noise_domain

if TYPE_CHECKING:
    from collections.abc import Callable

    from apollo_plugin.credentials import domain as credentials_domain
    from apollo_plugin.relay import domain as relay_domain
    from apollo_plugin.rpc import domain as rpc_domain

_LOGGER = logging.getLogger(__name__)


class DeviceSecretsProvider(Protocol):
    def ensure_bundle(self) -> credentials_domain.SecretsBundle: ...

    def get_device(self, device_id: str) -> credentials_domain.PairedDevice | None: ...

    def touch_device_last_seen(self, device_id: str) -> bool: ...


class NoiseRpcSessionHandler:
    def __init__(
        self,
        *,
        secrets_provider: DeviceSecretsProvider,
        cipher_factory: noise_domain.NoiseCipherFactory,
        rpc_server: rpc_domain.RpcSessionServer,
        framing_config: noise_domain.FramingConfig = (
            noise_domain.DEFAULT_FRAMING_CONFIG
        ),
        pairing_psk_resolver: Callable[[], bytes | None] | None = None,
    ) -> None:
        self._secrets_provider = secrets_provider
        self._cipher_factory = cipher_factory
        self._rpc_server = rpc_server
        self._framing_config = framing_config
        self._pairing_psk_resolver = pairing_psk_resolver

    async def __call__(
        self,
        signal: relay_domain.AppConnectSignal,
        data_channel: relay_domain.DataChannel,
    ) -> None:
        encrypted_channel = await self._accept_encrypted_channel(signal, data_channel)
        if encrypted_channel is None:
            await data_channel.close()
            return

        if signal.device_id is not None:
            self._secrets_provider.touch_device_last_seen(signal.device_id)

        try:
            await self._rpc_server.serve_channel(encrypted_channel)
        finally:
            await encrypted_channel.close()

    async def _accept_encrypted_channel(
        self,
        signal: relay_domain.AppConnectSignal,
        data_channel: relay_domain.DataChannel,
    ) -> noise_domain.NoiseEncryptedChannel | None:
        psk = self._resolve_psk(signal)
        if psk is None:
            _LOGGER.warning(
                "refusing connection without recognized credentials "
                "session_id=%s device_id=%s",
                signal.session_id,
                signal.device_id,
            )
            return None

        bundle = self._secrets_provider.ensure_bundle()
        cipher = self._cipher_factory.create(
            noise_domain.NoiseHandshakeConfig(
                role=noise_domain.NoiseRole.RESPONDER,
                psk=psk,
                local_static_private_key=bundle.keypair.private_key,
            ),
        )
        try:
            encrypted_channel, _ = await noise_domain.perform_responder_handshake(
                data_channel,
                cipher,
                framing_config=self._framing_config,
            )
        except noise_domain.NoiseSessionError as exc:
            _LOGGER.warning(
                "Noise handshake failed session_id=%s device_id=%s: %s",
                signal.session_id,
                signal.device_id,
                exc,
            )
            return None
        return encrypted_channel

    def _resolve_psk(self, signal: relay_domain.AppConnectSignal) -> bytes | None:
        if signal.device_id is not None:
            device = self._secrets_provider.get_device(signal.device_id)
            return device.shared_secret if device is not None else None
        if self._pairing_psk_resolver is not None:
            return self._pairing_psk_resolver()
        return None
