from __future__ import annotations

import asyncio
import collections
import dataclasses
import functools
import logging
from typing import TYPE_CHECKING, Protocol

from apollo_plugin.push import domain

if TYPE_CHECKING:
    from collections.abc import Awaitable, Callable

    from apollo_plugin.chat import domain as chat_domain
    from apollo_plugin.credentials import domain as credentials_domain

_LOGGER = logging.getLogger(__name__)
ACK_SECONDS = 3.0


class DeviceStore(Protocol):
    def list_devices(self) -> tuple[credentials_domain.PairedDevice, ...]: ...
    def clear_push_grant(self, device: credentials_domain.PairedDevice) -> bool: ...


class PreviewCipher(Protocol):
    def encrypt(
        self,
        *,
        key: bytes,
        conversation_id: str,
        kind: domain.Kind,
        content: domain.Preview,
    ) -> str: ...


@dataclasses.dataclass(frozen=True)
class Dependencies:
    devices: DeviceStore
    cipher: PreviewCipher
    send: Callable[[domain.Push], Awaitable[domain.Delivery]]
    title: Callable[[str], Awaitable[str | None]]
    scheduler: chat_domain.DeltaFlushScheduler
    next_id: Callable[[], str]


@dataclasses.dataclass(frozen=True)
class Notice:
    conversation_id: str
    kind: domain.Kind
    body: str
    title: str | None = None
    prompt_id: str | None = None
    message_id: int | None = None
    heading: str | None = None
    approval: domain.Approval | None = None


@dataclasses.dataclass
class _Waiting:
    event_id: str
    prompt_id: str
    delivered: set[tuple[str, str]] = dataclasses.field(default_factory=set, repr=False)
    closed: bool = False
    lock: asyncio.Lock = dataclasses.field(default_factory=asyncio.Lock)


@dataclasses.dataclass
class _ReadProgress:
    through_id: int = 0
    individual_ids: frozenset[int] = frozenset()
    delivered: dict[tuple[str, str], set[int]] = dataclasses.field(
        default_factory=dict, repr=False
    )
    lock: asyncio.Lock = dataclasses.field(default_factory=asyncio.Lock)

    def covers(self, message_id: int) -> bool:
        return message_id <= self.through_id or message_id in self.individual_ids


@dataclasses.dataclass(frozen=True)
class _Pending:
    notice: Notice
    timer: chat_domain.TimerHandle


class PushService:
    def __init__(self, deps: Dependencies) -> None:
        self._deps = deps
        self._pending: dict[str, _Pending] = {}
        self._waiting: dict[str, _Waiting] = {}
        self._reads: dict[str, _ReadProgress] = collections.defaultdict(_ReadProgress)

    def notify(self, notice: Notice, *, connected: bool) -> str:
        event_id = self._deps.next_id()
        waiting = None
        if notice.prompt_id is not None:
            waiting = _Waiting(event_id, notice.prompt_id)
            self._waiting[notice.conversation_id] = waiting
        timer = self._deps.scheduler.schedule_later(
            ACK_SECONDS if connected else 0,
            functools.partial(self._deliver, event_id, notice, waiting),
        )
        self._pending[event_id] = _Pending(notice, timer)
        return event_id

    def acknowledge(self, event_id: str) -> None:
        entry = self._pending.pop(event_id, None)
        if entry is not None:
            entry.timer.cancel()

    def acknowledge_read(
        self,
        conversation_id: str,
        through_id: int,
        *,
        individual_ids: tuple[int, ...] = (),
    ) -> None:
        progress = self._reads[conversation_id]
        advanced = through_id > progress.through_id
        if advanced:
            progress.through_id = through_id
            if progress.individual_ids:
                progress.individual_ids = frozenset(
                    item for item in progress.individual_ids if item > through_id
                )
        if individual_ids:
            progress.individual_ids = progress.individual_ids.union(individual_ids)
        for event_id, entry in tuple(self._pending.items()):
            notice = entry.notice
            if (
                notice.conversation_id == conversation_id
                and notice.kind in (domain.Kind.REPLY, domain.Kind.INBOX)
                and notice.message_id is not None
                and progress.covers(notice.message_id)
            ):
                self.acknowledge(event_id)
        if advanced and (progress.delivered or progress.lock.locked()):
            self._deps.scheduler.schedule_soon(
                functools.partial(self._dismiss, conversation_id, progress)
            )

    def retry_dismissals(self) -> None:
        for conversation_id, progress in self._reads.items():
            if progress.delivered and progress.through_id > 0:
                self._deps.scheduler.schedule_soon(
                    functools.partial(self._dismiss, conversation_id, progress)
                )

    def close_prompt(
        self, conversation_id: str, prompt_id: str, *, timeout: domain.Kind | None
    ) -> None:
        waiting = self._waiting.get(conversation_id)
        if waiting is None or waiting.prompt_id != prompt_id:
            return
        del self._waiting[conversation_id]
        waiting.closed = True
        self.acknowledge(waiting.event_id)
        if timeout is not None:
            self._deps.scheduler.schedule_soon(
                functools.partial(self._replace, waiting, conversation_id, timeout),
            )

    def forget(self, conversation_id: str) -> None:
        for event_id, entry in tuple(self._pending.items()):
            if entry.notice.conversation_id == conversation_id:
                self.acknowledge(event_id)
        self._waiting.pop(conversation_id, None)
        self._reads.pop(conversation_id, None)

    def close(self) -> None:
        for pending in self._pending.values():
            pending.timer.cancel()
        self._pending.clear()
        self._waiting.clear()
        self._reads.clear()

    async def _deliver(
        self, event_id: str, notice: Notice, waiting: _Waiting | None
    ) -> None:
        if self._pending.pop(event_id, None) is None:
            return
        if (
            notice.kind in (domain.Kind.REPLY, domain.Kind.INBOX)
            and notice.message_id is not None
        ):
            progress = self._reads[notice.conversation_id]
            async with progress.lock:
                if not progress.covers(notice.message_id):
                    await self._send_all(notice, progress)
            return
        if waiting is None:
            await self._send_all(notice)
            return
        async with waiting.lock:
            if self._waiting.get(notice.conversation_id) is waiting:
                await self._send_all(notice, waiting)

    async def _send_all(
        self, notice: Notice, tracking: _Waiting | _ReadProgress | None = None
    ) -> None:
        devices = self._deps.devices.list_devices()
        if not any(device.push_grant is not None for device in devices):
            return
        title = notice.title
        if title is None:
            title = await self._deps.title(notice.conversation_id)
            devices = self._deps.devices.list_devices()
        if isinstance(tracking, _Waiting) and tracking.closed:
            return
        title = title or "Hermes"
        if notice.heading is not None:
            title = f"{notice.heading} · {title}"
        await asyncio.gather(
            *(
                self._send_preview(device, grant, notice, title, tracking)
                for device in devices
                if (grant := device.push_grant) is not None
            )
        )

    async def _send_preview(
        self,
        device: credentials_domain.PairedDevice,
        grant: str,
        notice: Notice,
        title: str,
        tracking: _Waiting | _ReadProgress | None,
    ) -> None:
        message_id = notice.message_id
        if isinstance(tracking, _ReadProgress) and (
            self._reads.get(notice.conversation_id) is not tracking
            or message_id is None
            or tracking.covers(message_id)
        ):
            return
        preview = self._deps.cipher.encrypt(
            key=device.preview_key,
            conversation_id=notice.conversation_id,
            kind=notice.kind,
            content=domain.Preview(title, notice.body, notice.approval),
        )
        push = domain.Push(
            device.device_id,
            grant,
            notice.conversation_id,
            notice.kind,
            preview,
            message_id,
        )
        if await self._send(device, push) != domain.Delivery.SENT:
            return
        recipient = (device.device_id, grant)
        if isinstance(tracking, _Waiting):
            tracking.delivered.add(recipient)
        elif isinstance(tracking, _ReadProgress) and message_id is not None:
            tracking.delivered.setdefault(recipient, set()).add(message_id)

    async def _dismiss(self, conversation_id: str, progress: _ReadProgress) -> None:
        async with progress.lock:
            if (
                self._reads.get(conversation_id) is not progress
                or not progress.delivered
            ):
                return
            devices = {
                (device.device_id, device.push_grant): device
                for device in self._deps.devices.list_devices()
                if device.push_grant is not None
            }
            for stale in progress.delivered.keys() - devices.keys():
                del progress.delivered[stale]
            through_id = progress.through_id
            await asyncio.gather(
                *(
                    self._dismiss_device(
                        devices[key], key, conversation_id, through_id, progress
                    )
                    for key, ids in progress.delivered.items()
                    if min(ids) <= through_id
                )
            )

    async def _dismiss_device(
        self,
        device: credentials_domain.PairedDevice,
        key: tuple[str, str],
        conversation_id: str,
        through_id: int,
        progress: _ReadProgress,
    ) -> None:
        device_id, grant = key
        push = domain.Push(
            device_id, grant, conversation_id, domain.Kind.READ, None, through_id
        )
        if await self._send(device, push) == domain.Delivery.FAILED:
            return
        remaining = {
            message_id
            for message_id in progress.delivered.pop(key)
            if message_id > through_id
        }
        if remaining:
            progress.delivered[key] = remaining

    async def _replace(
        self, waiting: _Waiting, conversation_id: str, kind: domain.Kind
    ) -> None:
        async with waiting.lock:
            if not waiting.delivered or conversation_id in self._waiting:
                return
            for device in self._deps.devices.list_devices():
                grant = device.push_grant
                if grant is None or (device.device_id, grant) not in waiting.delivered:
                    continue
                await self._send(
                    device,
                    domain.Push(device.device_id, grant, conversation_id, kind, None),
                )

    async def _send(
        self, device: credentials_domain.PairedDevice, push: domain.Push
    ) -> domain.Delivery:
        result = await self._deps.send(push)
        if result == domain.Delivery.UNREGISTERED:
            self._deps.devices.clear_push_grant(device)
        elif result == domain.Delivery.FAILED:
            _LOGGER.warning("Relay could not deliver a %s notification", push.kind)
        return result
