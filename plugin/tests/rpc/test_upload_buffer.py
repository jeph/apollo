from __future__ import annotations

import asyncio
import hashlib
import io
import threading
from typing import TYPE_CHECKING

import pytest

from apollo_plugin.rpc import domain as rpc_domain
from apollo_plugin.rpc import upload_buffer

if TYPE_CHECKING:
    from collections.abc import Callable, Coroutine


def _files(*contents: bytes) -> list[rpc_domain.StagedFile]:
    return [
        rpc_domain.StagedFile(len(data), hashlib.sha256(data).hexdigest())
        for data in contents
    ]


class _Timer:
    def __init__(self, callback: Callable[[], Coroutine[object, object, None]]) -> None:
        self.callback = callback
        self.cancelled = False

    def cancel(self) -> None:
        self.cancelled = True


class _ManualScheduler:
    def __init__(self) -> None:
        self.timers: list[tuple[float, _Timer]] = []

    def schedule_later(
        self,
        delay_seconds: float,
        callback: Callable[[], Coroutine[object, object, None]],
    ) -> _Timer:
        timer = _Timer(callback)
        self.timers.append((delay_seconds, timer))
        return timer

    def schedule_soon(
        self, callback: Callable[[], Coroutine[object, object, None]]
    ) -> None:
        raise NotImplementedError


class _SlowFile(io.BytesIO):
    def __init__(self) -> None:
        super().__init__()
        self.writing = threading.Event()
        self.proceed = threading.Event()

    def write(self, data: object) -> int:
        assert isinstance(data, bytes)
        self.writing.set()
        assert self.proceed.wait(timeout=5)
        return super().write(data)


class TestUploadStore:
    def test_should_refuse_the_old_connection_after_a_newer_one_takes_over(
        self,
    ) -> None:
        async def scenario() -> None:
            store = upload_buffer.UploadStore(_ManualScheduler(), io.BytesIO)
            old = store.connect("phone")
            new = store.connect("phone")
            await old.append("message", 0, b"abc")

            assert await new.offset("message") == 3
            for offset, data in ((3, b"late"), (0, b"restart")):
                with pytest.raises(rpc_domain.InvalidParamsError):
                    await old.append("message", offset, data)
            await new.append("message", 3, b"d")

            assert await new.read("message", _files(b"a", b"bcd")) == (b"a", b"bcd")

        asyncio.run(scenario())

    def test_should_count_a_write_that_outlives_its_connection(self) -> None:
        async def scenario() -> None:
            file = _SlowFile()
            store = upload_buffer.UploadStore(_ManualScheduler(), lambda: file)
            old = store.connect("phone")
            write = asyncio.create_task(old.append("message", 0, b"abc"))
            await asyncio.to_thread(file.writing.wait)
            write.cancel()
            with pytest.raises(asyncio.CancelledError):
                await write
            new = store.connect("phone")
            resumed = asyncio.create_task(new.offset("message"))
            file.proceed.set()

            assert await resumed == 3
            await new.append("message", 3, b"d")
            assert await new.read("message", _files(b"abcd")) == (b"abcd",)

        asyncio.run(scenario())

    def test_should_drop_an_upload_a_day_after_its_last_chunk(self) -> None:
        async def scenario() -> None:
            scheduler = _ManualScheduler()
            files: list[io.BytesIO] = []

            def _open() -> io.BytesIO:
                files.append(io.BytesIO())
                return files[-1]

            store = upload_buffer.UploadStore(scheduler, _open)
            phone = store.connect("phone")
            await phone.append("message", 0, b"abc")
            await phone.append("message", 3, b"d")
            (_, first), (delay, last) = scheduler.timers

            assert first.cancelled
            assert (delay, last.cancelled) == (24 * 60 * 60, False)
            await last.callback()

            assert files[0].closed
            assert await phone.offset("message") == 0

        asyncio.run(scenario())
