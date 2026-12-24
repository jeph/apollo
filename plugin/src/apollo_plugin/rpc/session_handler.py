from __future__ import annotations

import asyncio
import dataclasses
import functools
import hmac
import logging
from typing import TYPE_CHECKING, Protocol

from apollo_plugin.credentials import domain as credentials_domain
from apollo_plugin.noise import domain as noise_domain
from apollo_plugin.relay import domain as relay_domain
from apollo_plugin.rpc import domain as rpc_domain

if TYPE_CHECKING:
    from collections.abc import Callable

_LOGGER = logging.getLogger(__name__)
_REVOCATION_CHECK_SECONDS = 0.25


class DeviceSecretsProvider(Protocol):
    def ensure_bundle(self) -> credentials_domain.SecretsBundle: ...

    def get_device(self, device_id: str) -> credentials_domain.PairedDevice | None: ...

    def touch_device_last_seen(self, device_id: str) -> bool: ...


@dataclasses.dataclass(frozen=True)
class _ResolvedSessionAuth:
    psk: bytes
    context: rpc_domain.RpcSessionContext


class _DeviceRevokedError(relay_domain.RelayTransportError):
    pass


@dataclasses.dataclass(frozen=True)
class _DeviceChannel:
    transport: relay_domain.DataChannel
    secrets: DeviceSecretsProvider
    device_id: str
    psk: bytes = dataclasses.field(repr=False)

    def require_paired(self) -> None:
        try:
            device = self.secrets.get_device(self.device_id)
        except credentials_domain.CorruptedSecretsStoreError as exc:
            raise _DeviceRevokedError from exc
        if device is None or not hmac.compare_digest(device.shared_secret, self.psk):
            raise _DeviceRevokedError

    async def recv_bytes(self) -> bytes | None:
        frame = await self.transport.recv_bytes()
        if frame is not None:
            self.require_paired()
        return frame

    async def send_bytes(self, payload: bytes) -> None:
        self.require_paired()
        await self.transport.send_bytes(payload)

    async def close(self) -> None:
        await self.transport.close()


@dataclasses.dataclass(frozen=True, kw_only=True)
class NoiseRpcSessionHandler:
    secrets_provider: DeviceSecretsProvider
    cipher_factory: noise_domain.NoiseCipherFactory
    rpc_server_factory: Callable[
        [rpc_domain.RpcSessionContext],
        rpc_domain.RpcSessionServer,
    ]
    pairing_challenge_provider: rpc_domain.PairingChallengeProvider | None = None
    on_device_revoked: Callable[[str], None] | None = None
    limits: relay_domain.RelayLimits = relay_domain.DEFAULT_LIMITS

    def admit(
        self, signal: relay_domain.AppConnectSignal
    ) -> relay_domain.DataSession | None:
        try:
            auth = self._resolve_auth(signal)
        except credentials_domain.CorruptedSecretsStoreError as exc:
            _LOGGER.warning("refusing connection because credentials are unavailable")
            raise relay_domain.SessionAdmissionUnavailableError from exc
        if auth is None:
            _LOGGER.warning("refusing connection without recognized credentials")
            return None
        return functools.partial(self._run, auth)

    async def _run(
        self, auth: _ResolvedSessionAuth, data_channel: relay_domain.DataChannel
    ) -> None:
        device = auth.context.authenticated_device
        try:
            if device is None:
                await self._serve(auth, data_channel)
                return
            channel = _DeviceChannel(
                data_channel, self.secrets_provider, device.device_id, auth.psk
            )
            await self._serve_device(auth, channel)
        except _DeviceRevokedError:
            _LOGGER.info("closing session without valid device credentials")
            if device is not None:
                self._device_revoked(device.device_id)
        except credentials_domain.CorruptedSecretsStoreError:
            _LOGGER.warning("closing session because credentials are unavailable")
        finally:
            await data_channel.close()

    def _device_revoked(self, device_id: str) -> None:
        if self.on_device_revoked is not None:
            self.on_device_revoked(device_id)

    async def _serve_device(
        self, auth: _ResolvedSessionAuth, channel: _DeviceChannel
    ) -> None:
        session = asyncio.create_task(self._serve(auth, channel))
        try:
            while True:
                done, _ = await asyncio.wait(
                    (session,), timeout=_REVOCATION_CHECK_SECONDS
                )
                if done:
                    return session.result()
                channel.require_paired()
        finally:
            session.cancel()
            await asyncio.gather(session, return_exceptions=True)

    async def _serve(
        self, auth: _ResolvedSessionAuth, channel: relay_domain.DataChannel
    ) -> None:
        encrypted = await self._accept_encrypted_channel(channel, auth.psk)
        if encrypted is None:
            return
        device = auth.context.authenticated_device
        if device is not None and not self.secrets_provider.touch_device_last_seen(
            device.device_id
        ):
            raise _DeviceRevokedError
        await self.rpc_server_factory(auth.context).serve_channel(encrypted)

    async def _accept_encrypted_channel(
        self,
        data_channel: relay_domain.DataChannel,
        psk: bytes,
    ) -> noise_domain.NoiseEncryptedChannel | None:
        bundle = self.secrets_provider.ensure_bundle()
        cipher = self.cipher_factory.create(
            noise_domain.NoiseHandshakeConfig(
                role=noise_domain.NoiseRole.RESPONDER,
                psk=psk,
                local_static_private_key=bundle.keypair.private_key,
            ),
        )
        try:
            async with asyncio.timeout(self.limits.noise_handshake_timeout_seconds):
                return await noise_domain.perform_responder_handshake(
                    data_channel, cipher
                )
        except (noise_domain.NoiseSessionError, TimeoutError) as exc:
            _LOGGER.warning("Noise handshake failed: %s", type(exc).__name__)
            return None

    def _resolve_auth(
        self,
        signal: relay_domain.AppConnectSignal,
    ) -> _ResolvedSessionAuth | None:
        if signal.device_id is not None:
            device = self.secrets_provider.get_device(signal.device_id)
            if device is None:
                self._device_revoked(signal.device_id)
                return None
            return _ResolvedSessionAuth(
                psk=device.shared_secret,
                context=rpc_domain.RpcSessionContext(
                    authenticated_device=rpc_domain.AuthenticatedDevice(
                        device_id=device.device_id,
                        device_name=device.name,
                        pairing_id=device.pairing_id,
                    ),
                ),
            )

        if self.pairing_challenge_provider is None or signal.challenge_id is None:
            return None
        challenge = self.pairing_challenge_provider.active_challenge()
        if challenge is None or not hmac.compare_digest(
            challenge.challenge_id.encode(), signal.challenge_id.encode()
        ):
            return None
        return _ResolvedSessionAuth(
            psk=challenge.psk,
            context=rpc_domain.RpcSessionContext(
                pair_handler=challenge.pair_handler,
            ),
        )
