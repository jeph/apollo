from __future__ import annotations

import asyncio
import json
import pathlib
import time
from typing import TYPE_CHECKING

from apollo_plugin.live import domain as live_domain

from apollo_dev.voice_cases import domain, performance

if TYPE_CHECKING:
    from collections.abc import Awaitable, Callable, Coroutine

_APP = pathlib.Path(__file__).parents[4] / "app"
_STOP_SECONDS = 5


type Look = Callable[[str | None, bytes], Awaitable[str | None]]
type WasTold = Callable[[domain.Message], Awaitable[bool | None]]


class AppDelivery:
    def __init__(self, was_told: WasTold, look: Look, pictures: pathlib.Path) -> None:
        self._was_told = was_told
        self._look = look
        self._pictures = pictures
        self._questions: set[asyncio.Task[None]] = set()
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
            self._read(process.stdout, on_send, on_happening, on_lost)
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

    def type(self, text: str) -> None:
        self._command("type", text=text)

    def screen(self, step: domain.Screen) -> None:
        match step.event:
            case "show":
                self._command("screen", picture=str(self._pictures / str(step.picture)))
            case "hide":
                self._command("hide_screen")
            case "decline":
                self._command("decline_screen")
            case "end":
                self._command("end_sharing")

    def hang_up(self) -> None:
        self._command("hang_up")

    async def close(self) -> None:
        process = self._process
        if process is None:
            return
        for task in (*self._questions, self._reading):
            if task is not None:
                task.cancel()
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
        self,
        lines: asyncio.StreamReader,
        on_send: Callable[[str], None],
        on_happening: Callable[[domain.Message], None],
        on_lost: Callable[[], None],
    ) -> None:
        async for line in lines:
            match json.loads(line):
                case {"type": "send", "message": str(message)}:
                    on_send(message)
                case {"type": "judge", "id": int(number), "telling": dict(telling)}:
                    self._begin(self._judge(number, telling, on_happening))
                case {
                    "type": "look",
                    "id": int(look_id),
                    "picture": str(picture),
                    "question": str() | None as question,
                }:
                    self._begin(
                        self._answer_look(look_id, question, picture, on_happening)
                    )
                case happening:
                    on_happening(happening)
        on_lost()

    def _begin(self, answering: Coroutine[None, None, None]) -> None:
        task = asyncio.create_task(answering)
        self._questions.add(task)
        task.add_done_callback(self._questions.discard)

    async def _judge(
        self,
        number: int,
        telling: domain.Message,
        on_happening: Callable[[domain.Message], None],
    ) -> None:
        started_at = time.monotonic()
        verdict = await self._was_told(telling)
        seconds = round(time.monotonic() - started_at, 2)
        on_happening({"type": "judged", "told": verdict, "seconds": seconds})
        self._command("judged", id=number, told=verdict)

    async def _answer_look(
        self,
        look_id: int,
        question: str | None,
        picture: str,
        on_happening: Callable[[domain.Message], None],
    ) -> None:
        text: str | None = None
        problem: str | None = None
        try:
            jpeg = await asyncio.to_thread(pathlib.Path(picture).read_bytes)
            text = await self._look(question, jpeg)
        except live_domain.LiveError as error:
            problem = repr(error)
        self._command("seen", id=look_id, text=text, failed=problem is not None)
        on_happening(
            {"type": "seen", "question": question, "text": text, "problem": problem}
        )
