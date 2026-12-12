from __future__ import annotations

import asyncio
import dataclasses
import hashlib
import hmac
import itertools
from typing import TYPE_CHECKING, Protocol

from apollo_plugin.push import domain

if TYPE_CHECKING:
    from collections.abc import Callable

    from apollo_plugin.credentials import domain as credentials


class NotPairedError(Exception):
    pass


class SupersededError(Exception):
    pass


class UnavailableError(Exception):
    pass


class GrantIssuer(Protocol):
    async def begin_push(self, push: domain.BeginPush) -> bool | None: ...

    async def confirm_push(self, push: domain.ConfirmPush) -> str | None: ...


@dataclasses.dataclass(frozen=True)
class Pairing:
    device_id: str
    pairing_id: bytes = dataclasses.field(repr=False)


@dataclasses.dataclass
class _Attempt:
    sequence: int
    destination: bytes = dataclasses.field(repr=False)
    binding: bytes = dataclasses.field(repr=False)
    ready: asyncio.Event = dataclasses.field(default_factory=asyncio.Event)
    confirming: bool = False


def _binding(pairing: Pairing, fid: str, request_id: str) -> bytes:
    return hashlib.sha256(pairing.pairing_id + f"{fid}\n{request_id}".encode()).digest()


class RegistrationService:
    def __init__(
        self,
        devices: credentials.SecretsService,
        relay: Callable[[], GrantIssuer | None],
    ) -> None:
        self._devices = devices
        self._relay = relay
        self._pending: dict[str, _Attempt] = {}
        self._sequence = itertools.count()

    def require_paired(self, pairing: Pairing) -> credentials.PairedDevice:
        device = self._devices.get_device(pairing.device_id)
        if device is None or not hmac.compare_digest(
            device.pairing_id, pairing.pairing_id
        ):
            raise NotPairedError
        return device

    def _issuer(self) -> GrantIssuer:
        issuer = self._relay()
        if issuer is None:
            raise UnavailableError
        return issuer

    def _discard(self, device_id: str) -> None:
        attempt = self._pending.pop(device_id, None)
        if attempt is not None:
            attempt.ready.set()

    def _finish(self, confirmed: _Attempt) -> None:
        superseded = [
            device_id
            for device_id, attempt in self._pending.items()
            if attempt.sequence <= confirmed.sequence
            and attempt.destination == confirmed.destination
        ]
        for device_id in superseded:
            self._discard(device_id)

    def _require_current(self, pairing: Pairing, attempt: _Attempt) -> None:
        if self._pending.get(pairing.device_id) is not attempt:
            raise SupersededError

    async def begin(self, pairing: Pairing, fid: str, request_id: str) -> bool:
        device = self.require_paired(pairing)
        self._discard(device.device_id)
        attempt = _Attempt(
            next(self._sequence),
            hashlib.sha256(fid.encode()).digest(),
            _binding(pairing, fid, request_id),
        )
        self._pending[device.device_id] = attempt
        try:
            authorized = await self._issuer().begin_push(
                domain.BeginPush(device.device_id, fid, request_id, device.push_grant)
            )
            self._require_current(pairing, attempt)
            current = self.require_paired(pairing)
            if authorized is None or (authorized and device.push_grant is None):
                raise UnavailableError
            if authorized:
                if current.push_grant != device.push_grant:
                    raise SupersededError
                return True
            if current.push_grant is not None and not self._devices.clear_push_grant(
                device
            ):
                raise SupersededError
            attempt.ready.set()
            return False
        finally:
            if not attempt.ready.is_set():
                self._discard(device.device_id)

    async def confirm(
        self, pairing: Pairing, fid: str, request_id: str, challenge: str
    ) -> None:
        attempt = self._pending.get(pairing.device_id)
        if (
            attempt is None
            or attempt.confirming
            or attempt.binding != _binding(pairing, fid, request_id)
        ):
            self.require_paired(pairing)
            raise SupersededError
        attempt.confirming = True
        try:
            await attempt.ready.wait()
            self._require_current(pairing, attempt)
            device = self.require_paired(pairing)
            grant = await self._issuer().confirm_push(
                domain.ConfirmPush(device.device_id, fid, request_id, challenge)
            )
            self._require_current(pairing, attempt)
            if grant is None:
                raise UnavailableError
            if not self._devices.set_push_grant(device, grant, fid):
                self.require_paired(pairing)
                raise SupersededError
            self._finish(attempt)
        finally:
            attempt.confirming = False

    def clear(self, pairing: Pairing) -> None:
        device = self.require_paired(pairing)
        self._discard(device.device_id)
        if not self._devices.clear_push_grant(device):
            raise SupersededError
