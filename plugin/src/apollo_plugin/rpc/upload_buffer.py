from __future__ import annotations

import asyncio
import contextlib
import tempfile
from typing import TYPE_CHECKING

from apollo_plugin.chat import attachments
from apollo_plugin.rpc import domain as rpc_domain

if TYPE_CHECKING:
    from collections.abc import Callable
    from typing import BinaryIO


class UploadBuffer:
    def __init__(
        self, open_file: Callable[[], BinaryIO] = tempfile.TemporaryFile
    ) -> None:
        self._open_file = open_file
        self._lock = asyncio.Lock()
        self._resources = contextlib.ExitStack()
        self._file: BinaryIO | None = None
        self._message_id: str | None = None
        self._offset = 0

    def close(self) -> None:
        self._file = None
        self._message_id = None
        self._offset = 0
        self._resources.close()

    async def append(self, message_id: str, offset: int, data: bytes) -> int:
        if offset + len(data) > attachments.MAX_BYTES:
            msg = "attachment limit exceeded"
            raise rpc_domain.InvalidParamsError(msg)
        async with self._lock:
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

    async def take(self, message_id: str, sizes: list[int]) -> tuple[bytes, ...]:
        async with self._lock:
            if (
                self._file is None
                or message_id != self._message_id
                or sum(sizes) != self._offset
            ):
                msg = "incomplete attachment upload"
                raise rpc_domain.InvalidParamsError(msg)
            try:
                return await asyncio.to_thread(_read_files, self._file, sizes)
            except OSError as exc:
                msg = "attachment staging unavailable"
                raise rpc_domain.GatewayUnavailableError(msg) from exc
            finally:
                self.close()


def _read_files(stream: BinaryIO, sizes: list[int]) -> tuple[bytes, ...]:
    stream.seek(0)
    files = tuple(stream.read(size) for size in sizes)
    if any(len(data) != size for data, size in zip(files, sizes, strict=True)):
        msg = "incomplete attachment data"
        raise OSError(msg)
    return files
