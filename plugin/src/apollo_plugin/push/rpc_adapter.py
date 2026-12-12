from __future__ import annotations

import contextlib
from typing import TYPE_CHECKING

from apollo_plugin.credentials import domain as credentials_domain
from apollo_plugin.push import registration
from apollo_plugin.rpc import domain as rpc_domain

if TYPE_CHECKING:
    from collections.abc import Callable, Generator


@contextlib.contextmanager
def _map_errors() -> Generator[None, None, None]:
    try:
        yield
    except registration.NotPairedError as exc:
        raise rpc_domain.UnauthorizedError from exc
    except registration.SupersededError as exc:
        msg = "Push authorization request is no longer current"
        raise rpc_domain.ConflictError(msg) from exc
    except (
        registration.UnavailableError,
        OSError,
        credentials_domain.CorruptedSecretsStoreError,
    ) as exc:
        msg = "Push authorization unavailable"
        raise rpc_domain.GatewayUnavailableError(msg) from exc


class PushRpcAdapter:
    def __init__(
        self,
        device: rpc_domain.AuthenticatedDevice,
        registrations: registration.RegistrationService,
        acknowledge: Callable[[str], None],
    ) -> None:
        self._pairing = registration.Pairing(device.device_id, device.pairing_id)
        self._registrations = registrations
        self._acknowledge = acknowledge

    async def handle_begin_push(
        self, request: rpc_domain.BeginPushRequest
    ) -> rpc_domain.BeginPushResponse:
        with _map_errors():
            authorized = await self._registrations.begin(
                self._pairing, request.fid, request.request_id
            )
        return rpc_domain.BeginPushResponse(authorized=authorized)

    async def handle_confirm_push(
        self, request: rpc_domain.ConfirmPushRequest
    ) -> rpc_domain.ConfirmPushResponse:
        with _map_errors():
            await self._registrations.confirm(
                self._pairing, request.fid, request.request_id, request.challenge
            )
        return rpc_domain.ConfirmPushResponse()

    async def handle_clear_push(
        self, request: rpc_domain.ClearPushRequest
    ) -> rpc_domain.ClearPushResponse:
        del request
        with _map_errors():
            self._registrations.clear(self._pairing)
        return rpc_domain.ClearPushResponse()

    async def handle_ack(
        self, request: rpc_domain.AckRequest
    ) -> rpc_domain.AckResponse:
        with _map_errors():
            self._registrations.require_paired(self._pairing)
        self._acknowledge(request.event_id)
        return rpc_domain.AckResponse(ok=True)
