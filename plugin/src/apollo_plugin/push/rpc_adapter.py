from __future__ import annotations

from typing import TYPE_CHECKING

from apollo_plugin.credentials import domain as credentials_domain
from apollo_plugin.rpc import domain as rpc_domain

if TYPE_CHECKING:
    from apollo_plugin.push import service


class PushRpcAdapter:
    def __init__(
        self,
        device_id: str,
        devices: credentials_domain.SecretsService,
        pushes: service.PushService,
    ) -> None:
        self._device_id = device_id
        self._devices = devices
        self._pushes = pushes

    async def handle_set_push_token(
        self, request: rpc_domain.SetPushTokenRequest
    ) -> rpc_domain.SetPushTokenResponse:
        try:
            paired = self._devices.set_push_token(self._device_id, request.token)
        except (OSError, credentials_domain.CorruptedSecretsStoreError) as exc:
            msg = "Cannot save notification settings"
            raise rpc_domain.GatewayUnavailableError(msg) from exc
        if not paired:
            raise rpc_domain.UnauthorizedError
        return rpc_domain.SetPushTokenResponse(ok=True)

    async def handle_ack(
        self, request: rpc_domain.AckRequest
    ) -> rpc_domain.AckResponse:
        if self._devices.get_device(self._device_id) is None:
            raise rpc_domain.UnauthorizedError
        self._pushes.acknowledge(request.event_id)
        return rpc_domain.AckResponse(ok=True)
