from __future__ import annotations

import dataclasses
import logging
from typing import TYPE_CHECKING, Protocol

from apollo_plugin.noise import domain as noise_domain
from apollo_plugin.rpc import domain as rpc_domain

if TYPE_CHECKING:
    from collections.abc import Callable

    from apollo_plugin.credentials import domain as credentials_domain
    from apollo_plugin.relay import domain as relay_domain

_LOGGER = logging.getLogger(__name__)


class DeviceSecretsProvider(Protocol):
    def ensure_bundle(self) -> credentials_domain.SecretsBundle: ...

    def get_device(self, device_id: str) -> credentials_domain.PairedDevice | None: ...

    def touch_device_last_seen(self, device_id: str) -> bool: ...


@dataclasses.dataclass(frozen=True)
class _ResolvedSessionAuth:
    psk: bytes
    context: rpc_domain.RpcSessionContext


class NoiseRpcSessionHandler:
    def __init__(
        self,
        *,
        secrets_provider: DeviceSecretsProvider,
        cipher_factory: noise_domain.NoiseCipherFactory,
        rpc_server_factory: Callable[
            [rpc_domain.RpcSessionContext],
            rpc_domain.RpcSessionServer,
        ],
        framing_config: noise_domain.FramingConfig = (
            noise_domain.DEFAULT_FRAMING_CONFIG
        ),
        pairing_challenge_provider: rpc_domain.PairingChallengeProvider | None = None,
    ) -> None:
        self._secrets_provider = secrets_provider
        self._cipher_factory = cipher_factory
        self._rpc_server_factory = rpc_server_factory
        self._framing_config = framing_config
        self._pairing_challenge_provider = pairing_challenge_provider

    async def __call__(
        self,
        signal: relay_domain.AppConnectSignal,
        data_channel: relay_domain.DataChannel,
    ) -> None:
        auth = self._resolve_auth(signal)
        if auth is None:
            _LOGGER.warning(
                "refusing connection without recognized credentials "
                "session_id=%s device_id=%s",
                signal.session_id,
                signal.device_id,
            )
            await data_channel.close()
            return

        encrypted_channel = await self._accept_encrypted_channel(
            signal,
            data_channel,
            auth.psk,
        )
        if encrypted_channel is None:
            await data_channel.close()
            return

        if signal.device_id is not None:
            self._secrets_provider.touch_device_last_seen(signal.device_id)

        rpc_server = self._rpc_server_factory(auth.context)
        try:
            await rpc_server.serve_channel(encrypted_channel)
        finally:
            await encrypted_channel.close()

    async def _accept_encrypted_channel(
        self,
        signal: relay_domain.AppConnectSignal,
        data_channel: relay_domain.DataChannel,
        psk: bytes,
    ) -> noise_domain.NoiseEncryptedChannel | None:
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

    def _resolve_auth(
        self,
        signal: relay_domain.AppConnectSignal,
    ) -> _ResolvedSessionAuth | None:
        if signal.device_id is not None:
            device = self._secrets_provider.get_device(signal.device_id)
            if device is None:
                return None
            return _ResolvedSessionAuth(
                psk=device.shared_secret,
                context=rpc_domain.RpcSessionContext(
                    authenticated_device=rpc_domain.AuthenticatedDevice(
                        device_id=device.device_id,
                        device_name=device.name,
                    ),
                ),
            )

        if self._pairing_challenge_provider is None:
            return None
        challenge = self._pairing_challenge_provider.active_challenge()
        if challenge is None:
            return None
        return _ResolvedSessionAuth(
            psk=challenge.psk,
            context=rpc_domain.RpcSessionContext(
                pair_handler=challenge.pair_handler,
            ),
        )
