from __future__ import annotations

import contextlib
from typing import TYPE_CHECKING

from apollo_plugin.credentials import domain as credentials_domain
from apollo_plugin.push import registration
from apollo_plugin.rpc import domain as rpc_domain

if TYPE_CHECKING:
    from collections.abc import Callable, Generator

    from apollo_plugin.push import service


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
        leave_unread: Callable[[str, str], None],
    ) -> None:
        self._pairing = registration.Pairing(device.device_id, device.pairing_id)
        self._registrations = registrations
        self._acknowledge = acknowledge
        self._leave_unread = leave_unread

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
        if request.is_seen:
            self._acknowledge(request.event_id)
        else:
            self._leave_unread(self._pairing.device_id, request.event_id)
        return rpc_domain.AckResponse(ok=True)


class TellingObserver:
    """Tells the pushes which chat the voice on one device is telling."""

    def __init__(
        self,
        observer: rpc_domain.SessionEventObserver,
        pushes: service.PushService,
        device_id: str,
    ) -> None:
        self._observer = observer
        self._pushes = pushes
        self._device_id = device_id

    async def register(self, sender: rpc_domain.EventSender) -> None:
        await self._observer.register(sender)

    async def set_visibility(
        self,
        sender: rpc_domain.EventSender,
        visibility: rpc_domain.SessionVisibility,
    ) -> None:
        self._pushes.tell(sender, self._device_id, visibility.telling_conversation_id)
        await self._observer.set_visibility(sender, visibility)

    def unregister(self, sender: rpc_domain.EventSender) -> None:
        self._observer.unregister(sender)
        self._pushes.disconnect(sender, self._device_id)
