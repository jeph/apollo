from __future__ import annotations

import asyncio
import json
from typing import TYPE_CHECKING

import pytest

from apollo_dev.voice_cases import domain, performance

if TYPE_CHECKING:
    from collections.abc import Callable

_HI = "Please find a table."
_WAIT = "Wait."
_CLOSED: domain.Message = {"type": "session.closed", "reason": "client_request"}
_HAND_OFF: domain.Message = {
    "type": "delegation.created",
    "item": {"content": [{"type": "input_text", "text": "find a table"}]},
}
_SEEN: domain.Message = {
    "type": "seen",
    "question": None,
    "text": "A chat",
    "problem": None,
}
_LOOK_ANSWER: domain.Message = {
    "channel": "speakable",
    "content": [{"text": "Tell the user now: It is a chat."}],
}
_TELL_NOW: domain.Message = {
    "channel": "speakable",
    "content": [{"text": "Tell the user now: 8:15"}],
}


def _turn(kind: str, turn_id: str, text: str) -> domain.Message:
    turn = {"id": turn_id, "role": "assistant", "transcript": text}
    return {"type": f"turn.{kind}", "turn": turn}


class _Call:
    microphone_level = 0.4
    voice_level = 0.0

    def __init__(
        self,
        *,
        hands_over: bool = True,
        is_lost: bool = False,
        ends_early: bool = False,
    ) -> None:
        self.time = 100.0
        self.seen = _SEEN
        self.news: list[performance.News] = []
        self.levels: set[float] = set()
        self.closed = 0
        self._hands_over = hands_over
        self._is_lost = is_lost
        self._ends_early = ends_early
        self._due: list[tuple[float, Callable[[], None]]] = []

    async def sleep(self, seconds: float) -> None:
        self.time += seconds
        await asyncio.sleep(0)
        due = [run for at, run in self._due if at <= self.time]
        self._due = [item for item in self._due if item[0] > self.time]
        for run in due:
            run()

    async def start(
        self,
        on_send: Callable[[str], None],
        on_happening: Callable[[domain.Message], None],
        on_lost: Callable[[], None],
    ) -> None:
        del on_lost
        self._on_send = on_send
        self._on_happening = on_happening

    async def call(
        self, on_message: Callable[[str], None], on_lost: Callable[[], None]
    ) -> None:
        self._on_message = on_message
        self._say({"type": "session.started", "session": {"id": "rtc_private"}})
        if self._is_lost:
            self._after(1, on_lost)
        if self._ends_early:
            self._after(1, lambda: self._say(_CLOSED))

    def play(self, text: str) -> float:
        if text == _HI and self._hands_over:
            self._after(2, lambda: self._say(_HAND_OFF))
        return 1.0

    def send(self, message: str) -> None:
        match json.loads(message):
            case {"type": "session.close"}:
                self._say(_CLOSED)
            case _:
                self._after(1, lambda: self._say(_turn("created", "a", " At")))
                self._after(4, lambda: self._say(_turn("done", "a", " At 8:15")))
                self._after(
                    4, lambda: self._on_happening({"type": "report", "news": "1"})
                )

    def hear(self, message: str) -> None:
        del message

    def set_microphone_level(self, level: float) -> None:
        self.levels.add(level)

    def add(self, news: performance.News) -> None:
        self.news.append(news)
        self._on_send(json.dumps(_TELL_NOW))

    def type(self, text: str) -> None:
        self._on_happening({"type": "log", "text": f"typed {text}"})

    def note(self, text: str) -> None:
        self._on_happening({"type": "log", "text": text})

    def screen(self, step: domain.Screen) -> None:
        state = "asking" if step.event == "show" else "off"
        self._after(1, lambda: self._on_happening({"type": "sharing", "state": state}))
        self._after(3, lambda: self._on_happening(self.seen))

    def hang_up(self) -> None:
        self._on_send('{"type": "session.close"}')

    async def close(self) -> None:
        self.closed += 1

    def _say(self, message: domain.Message) -> None:
        self._on_message(json.dumps(message))

    def _after(self, seconds: float, run: Callable[[], None]) -> None:
        self._due.append((self.time + seconds, run))


class _CallAboutTheScreen(_Call):
    def add(self, news: performance.News) -> None:
        del news

    def screen(self, step: domain.Screen) -> None:
        del step
        self._on_send(json.dumps(_LOOK_ANSWER))

    def send(self, message: str) -> None:
        if json.loads(message) != _LOOK_ANSWER:
            super().send(message)
            return
        self._say(_turn("created", "a", " It is"))
        self._say(_turn("done", "a", " It is a chat."))
        self._on_happening({"type": "report", "news": "screen-1"})


def _perform(call: _Call, *steps: domain.Step) -> list[tuple[str, domain.Message]]:
    case = domain.Case("mine", "My own case", 1, steps)
    run = performance.Performance(
        case, call, call, now=lambda: call.time, sleep=call.sleep
    )
    return [(entry.kind, entry.data) for entry in asyncio.run(run.perform()).entries]


class TestPerformance:
    def test_should_play_each_step_at_its_moment_and_record_both_sides(self) -> None:
        call = _Call()

        entries = _perform(
            call,
            domain.Say(_HI),
            domain.WaitFor("hand_off"),
            domain.Note("still looking"),
            domain.Deliver("result", (("8:15",),), "8:15", answers=1),
            domain.WaitFor("telling"),
            domain.Say(_WAIT, during="voice"),
            domain.WaitFor("settled"),
        )

        assert entries == [
            ("event", {"type": "session.started"}),
            ("step", {"step": 0, "seconds": 1.0}),
            ("event", _HAND_OFF),
            ("step", {"step": 2}),
            ("app", {"type": "log", "text": "still looking"}),
            ("step", {"step": 3}),
            ("sent", _TELL_NOW),
            ("event", _turn("created", "a", " At")),
            ("step", {"step": 5, "seconds": 1.0}),
            ("event", _turn("done", "a", " At 8:15")),
            ("app", {"type": "report", "news": "1"}),
            ("sent", {"type": "session.close"}),
            ("event", _CLOSED),
        ]
        assert call.news == [performance.News("1", "result", "8:15", "find a table")]
        assert call.levels == {0.4}
        assert call.closed == 2

    def test_should_answer_what_the_user_types(self) -> None:
        call = _Call()

        entries = _perform(
            call,
            domain.Type("For 5 people, café 🍽"),
            domain.Deliver("result", (("8:15",),), "8:15", answers=1),
        )

        assert entries[1:4] == [
            ("step", {"step": 0}),
            ("app", {"type": "log", "text": "typed For 5 people, café 🍽"}),
            ("step", {"step": 1}),
        ]
        assert call.news == [
            performance.News("1", "result", "8:15", "For 5 people, café 🍽")
        ]

    def test_should_hang_up_when_an_awaited_moment_never_comes(self) -> None:
        call = _Call(hands_over=False)

        entries = _perform(
            call, domain.Say(_HI), domain.WaitFor("hand_off"), domain.Say(_WAIT)
        )

        assert entries == [
            ("event", {"type": "session.started"}),
            ("step", {"step": 0, "seconds": 1.0}),
            ("stuck", {"waiting_for": "hand_off"}),
            ("sent", {"type": "session.close"}),
            ("event", _CLOSED),
        ]

    def test_should_stop_when_a_result_has_no_request_yet(self) -> None:
        entries = _perform(
            _Call(), domain.Deliver("result", (("8:15",),), "8:15", answers=1)
        )

        assert entries == [
            ("event", {"type": "session.started"}),
            ("step", {"step": 0}),
            ("problem", {"problem": "request 1 came later than its result"}),
        ]

    def test_should_let_the_voice_finish_before_hanging_up(self) -> None:
        entries = _perform(
            _Call(),
            domain.Deliver("unrequested", (("8:15",),), "8:15"),
            domain.WaitFor("telling"),
        )

        assert entries[-4:] == [
            ("event", _turn("done", "a", " At 8:15")),
            ("app", {"type": "report", "news": "1"}),
            ("sent", {"type": "session.close"}),
            ("event", _CLOSED),
        ]

    def test_should_report_a_call_that_ended_before_its_last_step(self) -> None:
        entries = _perform(_Call(ends_early=True), domain.Wait(60), domain.Say(_HI))

        assert entries[:3] == [
            ("event", {"type": "session.started"}),
            ("event", _CLOSED),
            ("problem", {"problem": "the call ended early: client_request"}),
        ]
        assert "step" not in [kind for kind, _ in entries]

    def test_should_report_a_lost_call_and_stop(self) -> None:
        entries = _perform(_Call(is_lost=True), domain.Wait(60), domain.Say(_HI))

        assert entries[:2] == [
            ("event", {"type": "session.started"}),
            ("problem", {"problem": "the call was lost"}),
        ]
        assert "step" not in [kind for kind, _ in entries]

    def test_should_wait_for_what_happens_to_the_screen(self) -> None:
        call = _Call()

        entries = _perform(
            call,
            domain.Screen("show", "chat.jpg"),
            domain.WaitFor("screen_question"),
            domain.WaitFor("screen_note"),
            domain.Screen("end"),
            domain.WaitFor("screen_left"),
            domain.Say(_WAIT),
        )

        assert entries[1:7] == [
            ("step", {"step": 0}),
            ("app", {"type": "sharing", "state": "asking"}),
            ("app", _SEEN),
            ("step", {"step": 3}),
            ("app", {"type": "sharing", "state": "off"}),
            ("step", {"step": 5, "seconds": 1.0}),
        ]

    @pytest.mark.parametrize("event", ["given", "telling", "settled"])
    def test_should_not_take_an_answer_from_the_screen_for_news(
        self, event: domain.Awaited
    ) -> None:
        news = domain.Deliver("unrequested", (("8:15",),), "Nadia comes at 8:15.")

        entries = _perform(
            _CallAboutTheScreen(),
            news,
            domain.Screen("show", "chat.jpg"),
            domain.WaitFor(event),
        )

        assert ("stuck", {"waiting_for": event}) in entries

    def test_should_not_take_a_failed_look_for_a_note(self) -> None:
        call = _Call()
        call.seen = {**_SEEN, "problem": "TooSlowError()"}

        entries = _perform(
            call, domain.Screen("show", "chat.jpg"), domain.WaitFor("screen_note")
        )

        assert ("stuck", {"waiting_for": "screen_note"}) in entries
