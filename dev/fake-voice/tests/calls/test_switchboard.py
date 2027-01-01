from __future__ import annotations

import asyncio

from apollo_fake_voice.calls import switchboard


class BrokenLine:
    def __init__(self) -> None:
        self.ended_by = ""
        self.is_closed = asyncio.Event()

    async def answer(self) -> str:
        return "the answer"

    async def run(self) -> None:
        msg = "A bug"
        raise ValueError(msg)

    async def close(self) -> None:
        self.is_closed.set()

    def end(self, reason: str) -> None:
        self.ended_by = reason


async def test_should_end_and_close_a_call_that_breaks_off() -> None:
    line = BrokenLine()

    await switchboard.Switchboard().connect(line)
    await asyncio.wait_for(line.is_closed.wait(), 5)

    assert line.ended_by == "broken_off"
