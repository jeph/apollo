from __future__ import annotations

import asyncio
import dataclasses
import json
from typing import TYPE_CHECKING, Protocol

from apollo_dev.voice_cases import domain

if TYPE_CHECKING:
    from collections.abc import Awaitable, Callable, Mapping

_TICK_SECONDS = 0.05
_BEGIN_SECONDS = 15.0
_GAP_SECONDS = 0.7
_ANSWER_SECONDS = 3.0
_GOODBYE_SECONDS = 3.0
_LONGEST_SENTENCE_SECONDS = 30.0
_OPENING_LETTERS = 24
_APPROVAL_OPENING = "approve"
_PATIENCE_SECONDS: Mapping[domain.Awaited, float] = {
    "hand_off": 25,
    "quiet": 60,
    "given": 40,
    "telling": 40,
    "answer": 25,
    "settled": 120,
    "screen_question": 25,
    "screen_note": 25,
    "screen_left": 25,
}


class CallFailedError(RuntimeError):
    pass


class Phone(Protocol):
    @property
    def microphone_level(self) -> float: ...

    @property
    def voice_level(self) -> float: ...

    async def call(
        self, on_message: Callable[[str], None], on_lost: Callable[[], None]
    ) -> None: ...

    def play(self, text: str) -> float: ...

    def send(self, message: str) -> None: ...

    async def close(self) -> None: ...


@dataclasses.dataclass(frozen=True)
class News:
    id: str
    kind: domain.NewsKind
    text: str
    request: str | None


class Delivery(Protocol):
    async def start(
        self,
        on_send: Callable[[str], None],
        on_happening: Callable[[domain.Message], None],
        on_lost: Callable[[], None],
    ) -> None: ...

    def hear(self, message: str) -> None: ...

    def set_microphone_level(self, level: float) -> None: ...

    def add(self, news: News) -> None: ...

    def note(self, text: str) -> None: ...

    def type(self, text: str) -> None: ...

    def screen(self, step: domain.Screen) -> None: ...

    def hang_up(self) -> None: ...

    async def close(self) -> None: ...


class Performance:
    def __init__(
        self,
        case: domain.Case,
        phone: Phone,
        delivery: Delivery,
        *,
        now: Callable[[], float],
        sleep: Callable[[float], Awaitable[None]],
    ) -> None:
        self._case = case
        self._phone = phone
        self._delivery = delivery
        self._now = now
        self._sleep = sleep
        self._entries: list[domain.Entry] = []
        self._started_at = 0.0
        self._hand_offs: list[str] = []
        self._requests: list[str] = []
        self._talking: set[object] = set()
        self._turn_began_at = 0.0
        self._sound_at = 0.0
        self._said_at = 0.0
        self._user_until = 0.0
        self._delivered: set[object] = set()
        self._openings: list[str] = []
        self._given_at: float | None = None
        self._settled: set[object] = set()
        self._sharing: object = None
        self._screen_shown_at = 0.0
        self._screen_noted_at = 0.0
        self._is_over = False
        self._has_hung_up = False

    async def perform(self) -> domain.Recording:
        try:
            await self._delivery.start(
                self._send, self._on_happening, lambda: self._lose("the app's part")
            )
            self._started_at = self._now()
            await self._phone.call(self._hear, lambda: self._lose("the call"))
            await self._begin()
            levels = asyncio.create_task(self._report_levels())
            try:
                await self._play_steps()
            finally:
                levels.cancel()
            await self._hang_up()
        except CallFailedError as error:
            self._write("problem", {"problem": str(error)})
        finally:
            await self._phone.close()
            await self._delivery.close()
        return domain.Recording(self._case.name, tuple(self._entries))

    @property
    def _at(self) -> float:
        return round(self._now() - self._started_at, 2)

    @property
    def _has_begun(self) -> bool:
        return any(entry.kind == "event" for entry in self._entries)

    async def _begin(self) -> None:
        await self._sleep_at_most(
            _BEGIN_SECONDS, lambda: self._has_begun or self._is_over
        )
        if not self._has_begun:
            msg = "the call did not begin"
            raise CallFailedError(msg)

    async def _play_steps(self) -> None:
        for index, step in enumerate(self._case.steps):
            if isinstance(step, domain.WaitFor):
                if not await self._wait_for(step):
                    return
            elif isinstance(step, domain.Wait):
                await self._sleep_at_most(step.seconds, lambda: self._is_over)
            else:
                self._act(index, step)
            if self._is_over:
                return

    def _act(
        self,
        index: int,
        step: domain.Say | domain.Type | domain.Deliver | domain.Note | domain.Screen,
    ) -> None:
        match step:
            case domain.Say():
                seconds = self._phone.play(step.text)
                self._said_at = self._at
                self._user_until = self._at + seconds
                self._write("step", {"step": index, "seconds": seconds})
            case domain.Type():
                self._write("step", {"step": index})
                self._requests.append(step.text)
                self._delivery.type(step.text)
            case domain.Deliver():
                self._write("step", {"step": index})
                self._deliver(step)
            case domain.Note():
                self._write("step", {"step": index})
                self._delivery.note(step.text)
            case domain.Screen():
                self._write("step", {"step": index})
                self._screen_shown_at = self._now()
                self._delivery.screen(step)

    def _deliver(self, step: domain.Deliver) -> None:
        request: str | None = None
        if step.answers is not None:
            if step.answers > len(self._requests):
                msg = f"request {step.answers} came later than its result"
                raise CallFailedError(msg)
            request = self._requests[step.answers - 1]
        news_id = str(len(self._delivered) + 1)
        self._delivered.add(news_id)
        self._openings.append(step.text[:_OPENING_LETTERS] or _APPROVAL_OPENING)
        self._given_at = None
        self._delivery.add(News(news_id, step.kind, step.text, request))

    async def _wait_for(self, step: domain.WaitFor) -> bool:
        def has_happened() -> bool:
            return self._has_happened(step)

        await self._sleep_at_most(
            _PATIENCE_SECONDS[step.event], lambda: has_happened() or self._is_over
        )
        if has_happened():
            return True
        if not self._is_over:
            self._write("stuck", {"waiting_for": step.event})
        return False

    def _has_happened(self, step: domain.WaitFor) -> bool:
        given_at = self._given_at
        happened: Mapping[domain.Awaited, bool] = {
            "hand_off": len(self._hand_offs) >= step.count,
            "quiet": self._is_quiet,
            "given": given_at is not None,
            "telling": given_at is not None and self._turn_began_at > given_at,
            "answer": self._turn_began_at > self._said_at,
            "settled": self._delivered <= self._settled,
            "screen_question": self._sharing == "asking",
            "screen_note": self._screen_noted_at > self._screen_shown_at,
            "screen_left": self._sharing == "off",
        }
        return happened[step.event]

    @property
    def _is_quiet(self) -> bool:
        quiet_for = self._at - max(self._sound_at, self._user_until)
        is_answered = (
            self._sound_at > self._user_until
            or self._at - self._user_until >= _ANSWER_SECONDS
        )
        return not self._talking and quiet_for >= _GAP_SECONDS and is_answered

    async def _report_levels(self) -> None:
        while True:
            self._delivery.set_microphone_level(self._phone.microphone_level)
            if self._phone.voice_level >= domain.AUDIBLE_LEVEL:
                self._sound_at = self._at
            await self._sleep(_TICK_SECONDS)

    async def _hang_up(self) -> None:
        await self._sleep_at_most(
            _LONGEST_SENTENCE_SECONDS, lambda: self._is_over or not self._talking
        )
        self._has_hung_up = True
        self._delivery.hang_up()
        await self._sleep_at_most(_GOODBYE_SECONDS, lambda: self._is_over)

    async def _sleep_at_most(self, seconds: float, until: Callable[[], bool]) -> None:
        end = self._now() + seconds
        while not until() and self._now() < end:
            await self._sleep(_TICK_SECONDS)

    def _hear(self, message: str) -> None:
        event = json.loads(message)
        # The session holds the call ID, which must not end up in recordings.
        self._write("event", {k: v for k, v in event.items() if k != "session"})
        self._delivery.hear(message)
        match event:
            case {"type": "turn.created", "turn": {"role": "assistant", "id": turn_id}}:
                self._talking.add(turn_id)
                self._turn_began_at = self._at
            case {"type": "turn.done", "turn": {"id": turn_id}}:
                self._talking.discard(turn_id)
            case {
                "type": "delegation.created",
                "item": {"content": [{"text": str(text)}, *_]},
            }:
                self._hand_offs.append(text)
                self._requests.append(text)
            case {"type": "session.closed"}:
                if not self._has_hung_up:
                    reason = f"the call ended early: {event.get('reason')}"
                    self._write("problem", {"problem": reason})
                self._is_over = True
            case _:
                pass

    def _send(self, message: str) -> None:
        content = json.loads(message)
        self._write("sent", content)
        match content:
            case {"channel": "speakable", "content": [{"text": str(text)}, *_]}:
                # The app also has the voice tell what it saw on the screen.
                if any(opening in text for opening in self._openings):
                    self._given_at = self._at
            case _:
                pass
        self._phone.send(message)

    def _on_happening(self, happening: domain.Message) -> None:
        self._write("app", happening)
        match happening:
            case {"type": "report", "news": news}:
                self._settled.add(news)
            case {"type": "sharing", "state": state}:
                self._sharing = state
            case {"type": "seen", "question": None, "problem": None}:
                self._screen_noted_at = self._now()
            case _:
                pass

    def _lose(self, what: str) -> None:
        if not self._is_over:
            self._write("problem", {"problem": f"{what} was lost"})
            self._is_over = True

    def _write(self, kind: domain.EntryKind, data: domain.Message) -> None:
        self._entries.append(domain.Entry(self._at, kind, data))
