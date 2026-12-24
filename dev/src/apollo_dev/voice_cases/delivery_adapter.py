from __future__ import annotations

import asyncio
import json
import pathlib
from typing import TYPE_CHECKING

from apollo_dev.voice_cases import domain, performance

if TYPE_CHECKING:
    from collections.abc import Callable

_APP = pathlib.Path(__file__).parents[4] / "app"
_STOP_SECONDS = 5


class AppDelivery:
    def __init__(self) -> None:
        self._process: asyncio.subprocess.Process | None = None
        self._reading: asyncio.Task[None] | None = None

    async def start(
        self,
        on_send: Callable[[str], None],
        on_happening: Callable[[domain.Message], None],
        on_lost: Callable[[], None],
    ) -> None:
        try:
            process = await asyncio.create_subprocess_exec(
                "dart",
                "run",
                "tool/live_delivery.dart",
                cwd=_APP,
                stdin=asyncio.subprocess.PIPE,
                stdout=asyncio.subprocess.PIPE,
            )
        except OSError as error:
            msg = f"Dart is needed for the app's wording and timing: {error}"
            raise performance.CallFailedError(msg) from error
        self._process = process
        if process.stdout is None or not await process.stdout.readline():
            msg = "app/tool/live_delivery.dart did not start"
            raise performance.CallFailedError(msg)
        self._reading = asyncio.create_task(
            _read(process.stdout, on_send, on_happening, on_lost)
        )

    def hear(self, message: str) -> None:
        self._command("hear", message=message)

    def set_microphone_level(self, level: float) -> None:
        self._command("microphone", level=level)

    def add(self, news: performance.News) -> None:
        self._command(
            "add", id=news.id, kind=news.kind, text=news.text, request=news.request
        )

    def note(self, text: str) -> None:
        self._command("note", text=text)

    def hang_up(self) -> None:
        self._command("hang_up")

    async def close(self) -> None:
        process = self._process
        if process is None:
            return
        if self._reading is not None:
            self._reading.cancel()
        if process.stdin is not None:
            process.stdin.close()
        try:
            async with asyncio.timeout(_STOP_SECONDS):
                await process.wait()
        except TimeoutError:
            process.kill()
            await process.wait()

    def _command(self, command_type: str, **details: object) -> None:
        if self._process is not None and self._process.stdin is not None:
            line = json.dumps({"type": command_type, **details}) + "\n"
            self._process.stdin.write(line.encode())


async def _read(
    lines: asyncio.StreamReader,
    on_send: Callable[[str], None],
    on_happening: Callable[[domain.Message], None],
    on_lost: Callable[[], None],
) -> None:
    async for line in lines:
        match json.loads(line):
            case {"type": "send", "message": str(message)}:
                on_send(message)
            case happening:
                on_happening(happening)
    on_lost()
