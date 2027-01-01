from __future__ import annotations

import asyncio
import gc
import logging
from typing import Protocol

from apollo_fake_voice.calls import desk

_LOGGER = logging.getLogger(__name__)


class Line(Protocol):
    async def answer(self) -> str: ...

    async def run(self) -> None: ...

    async def close(self) -> None: ...

    def end(self, reason: str) -> None: ...


class Switchboard:
    def __init__(self) -> None:
        self._talking: dict[asyncio.Task[None], Line] = {}
        self._closing: set[asyncio.Task[None]] = set()
        self._times_hung_up = 0

    async def connect(self, line: Line) -> str:
        times_hung_up = self._times_hung_up
        try:
            answer = await line.answer()
        except BaseException:
            await line.close()
            raise
        if self._times_hung_up != times_hung_up:
            await line.close()
            msg = "The fake voice hung up while this call was starting."
            raise desk.HungUpWhileStartingError(msg)
        talking = asyncio.create_task(line.run())
        self._talking[talking] = line
        talking.add_done_callback(self._talking.pop)
        closing = asyncio.create_task(_close_after(talking, line))
        self._closing.add(closing)
        closing.add_done_callback(self._forget)
        return answer

    def _forget(self, closing: asyncio.Task[None]) -> None:
        self._closing.discard(closing)
        # PyAV's audio resampler is part of a reference cycle, so its threads live on
        # until they are collected.
        gc.collect()

    async def hang_up_all(self, reason: str) -> None:
        self._times_hung_up += 1
        self._interrupt_all(reason)
        if self._closing:
            await asyncio.wait(self._closing)

    def _interrupt_all(self, reason: str) -> None:
        for talking, line in self._talking.items():
            line.end(reason)
            talking.cancel()


async def _close_after(talking: asyncio.Task[None], line: Line) -> None:
    await asyncio.wait([talking])
    if not talking.cancelled() and (error := talking.exception()) is not None:
        _LOGGER.error("A call broke off", exc_info=error)
        line.end("broken_off")
    await line.close()
