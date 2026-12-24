from __future__ import annotations

import asyncio
import contextlib
import hashlib
import itertools
import tempfile
from typing import TYPE_CHECKING

from apollo_plugin.chat import attachments
from apollo_plugin.rpc import domain as rpc_domain

if TYPE_CHECKING:
    from collections.abc import Callable
    from typing import BinaryIO

    from apollo_plugin.chat import domain as chat_domain

RETENTION_SECONDS = 24 * 60 * 60


class UploadStore:
    def __init__(
        self,
        scheduler: chat_domain.DeltaFlushScheduler,
        open_file: Callable[[], BinaryIO] = tempfile.TemporaryFile,
    ) -> None:
        self._scheduler = scheduler
        self._open_file = open_file
        self._uploads: dict[str, _DeviceUpload] = {}
        self._expiries: dict[str, chat_domain.TimerHandle] = {}
        self._connections = itertools.count()

    def connect(self, device_id: str) -> UploadSession:
        return UploadSession(self, device_id, next(self._connections))

    def discard(self, device_id: str) -> None:
        expiry = self._expiries.pop(device_id, None)
        if expiry is not None:
            expiry.cancel()
        upload = self._uploads.pop(device_id, None)
        if upload is not None:
            upload.close()

    def close(self) -> None:
        for device_id in tuple(self._uploads):
            self.discard(device_id)

    def retain(self, device_id: str) -> _DeviceUpload:
        async def _expire() -> None:
            self._expiries.pop(device_id, None)
            self.discard(device_id)

        previous = self._expiries.pop(device_id, None)
        if previous is not None:
            previous.cancel()
        self._expiries[device_id] = self._scheduler.schedule_later(
            RETENTION_SECONDS, _expire
        )
        return self._uploads.setdefault(device_id, _DeviceUpload(self._open_file))


class UploadSession:
    def __init__(self, store: UploadStore, device_id: str, connection: int) -> None:
        self._store = store
        self._device_id = device_id
        self._connection = connection

    async def offset(self, message_id: str) -> int:
        upload = self._store.retain(self._device_id)
        return await upload.offset(self._connection, message_id)

    async def append(self, message_id: str, offset: int, data: bytes) -> int:
        if offset + len(data) > attachments.MAX_BYTES:
            msg = "attachment limit exceeded"
            raise rpc_domain.InvalidParamsError(msg)
        upload = self._store.retain(self._device_id)
        return await asyncio.shield(
            upload.append(self._connection, message_id, offset, data)
        )

    async def read(
        self, message_id: str, expected: list[rpc_domain.StagedFile]
    ) -> tuple[bytes, ...]:
        upload = self._store.retain(self._device_id)
        return await asyncio.shield(upload.read(self._connection, message_id, expected))

    async def finish(self, message_id: str) -> None:
        await self._store.retain(self._device_id).finish(self._connection, message_id)


class _DeviceUpload:
    def __init__(self, open_file: Callable[[], BinaryIO]) -> None:
        self._open_file = open_file
        self._lock = asyncio.Lock()
        self._resources = contextlib.ExitStack()
        self._connection = -1
        self._file: BinaryIO | None = None
        self._message_id: str | None = None
        self._offset = 0

    def close(self) -> None:
        self._file = None
        self._message_id = None
        self._offset = 0
        self._resources.close()

    async def offset(self, connection: int, message_id: str) -> int:
        async with self._lock:
            self._claim(connection)
            return self._offset if message_id == self._message_id else 0

    async def append(
        self, connection: int, message_id: str, offset: int, data: bytes
    ) -> int:
        async with self._lock:
            self._claim(connection)
            try:
                if offset == 0:
                    self.close()
                    self._file = self._resources.enter_context(self._open_file())
                    self._message_id = message_id
                if (
                    self._file is None
                    or message_id != self._message_id
                    or offset != self._offset
                ):
                    msg = "unexpected upload offset or message"
                    raise rpc_domain.InvalidParamsError(msg)
                self._offset += await asyncio.to_thread(self._file.write, data)
            except OSError as exc:
                self.close()
                msg = "attachment staging unavailable"
                raise rpc_domain.GatewayUnavailableError(msg) from exc
            return self._offset

    async def read(
        self, connection: int, message_id: str, expected: list[rpc_domain.StagedFile]
    ) -> tuple[bytes, ...]:
        async with self._lock:
            self._claim(connection)
            if (
                self._file is None
                or message_id != self._message_id
                or sum(file.size_bytes for file in expected) != self._offset
            ):
                msg = "incomplete attachment upload"
                raise rpc_domain.InvalidParamsError(msg)
            try:
                return await asyncio.to_thread(_read_files, self._file, expected)
            except OSError as exc:
                self.close()
                msg = "attachment staging unavailable"
                raise rpc_domain.GatewayUnavailableError(msg) from exc

    async def finish(self, connection: int, message_id: str) -> None:
        async with self._lock:
            if connection == self._connection and message_id == self._message_id:
                self.close()

    def _claim(self, connection: int) -> None:
        if connection < self._connection:
            msg = "a newer connection took over this upload"
            raise rpc_domain.InvalidParamsError(msg)
        self._connection = connection


def _read_files(
    stream: BinaryIO, expected: list[rpc_domain.StagedFile]
) -> tuple[bytes, ...]:
    stream.seek(0)
    files = tuple(stream.read(file.size_bytes) for file in expected)
    if any(
        hashlib.sha256(data).hexdigest() != file.sha256
        for data, file in zip(files, expected, strict=True)
    ):
        msg = "damaged attachment data"
        raise OSError(msg)
    return files
