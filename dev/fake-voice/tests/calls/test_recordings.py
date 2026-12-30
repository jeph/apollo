from __future__ import annotations

import itertools
import json
import pathlib
from typing import TYPE_CHECKING

import pytest

from apollo_fake_voice import main
from apollo_fake_voice.calls import (
    control_messages,
    conversation,
    events,
    openai_messages,
    scripts,
)
from tests.calls import call_client

if TYPE_CHECKING:
    from collections.abc import Callable, Iterable

RECORDINGS = pathlib.Path(__file__).parents[2] / "recordings"

_MOST_TICKS = 300


def recorded(name: str, kind: str = "event") -> list[call_client.Message]:
    log = json.loads((RECORDINGS / f"{name}.json").read_text())
    return [entry["data"] for entry in log if entry["kind"] == kind]


def outline(events: Iterable[call_client.Message]) -> list[str]:
    steps: list[str] = []
    for event in events:
        kind = str(event["type"])
        if kind in {"session.usage.updated", "turn.delta"}:
            continue
        if kind in {"turn.created", "turn.done"}:
            kind = f"{kind} {call_client.field(event, 'turn', 'role')}"
        if not steps or steps[-1] != kind:
            steps.append(kind)
    return steps


def turn_order(events: Iterable[call_client.Message]) -> list[str]:
    return [step for step in outline(events) if step.startswith("turn.")]


def shape(value: object) -> object:
    if isinstance(value, dict):
        return {name: shape(item) for name, item in value.items()}
    if isinstance(value, list):
        return [shape(item) for item in value[:1]]
    return type(value).__name__


def shapes(events: Iterable[call_client.Message]) -> dict[str, object]:
    return {str(event["type"]): shape(event) for event in events}


def spoken_by(events: Iterable[call_client.Message], kind: str) -> str:
    return "".join(
        str(call_client.field(event, "item", "text"))
        for event in events
        if event["type"] == f"{kind}.added"
    )


def turns_from_pieces(events: Iterable[call_client.Message]) -> dict[object, object]:
    turns: dict[object, object] = {}
    for event in events:
        if event["type"] == "turn.created":
            turn_id = call_client.field(event, "turn", "id")
            turns[turn_id] = call_client.field(event, "turn", "transcript")
        if event["type"] == "turn.delta":
            turns[event["turn_id"]] = f"{turns[event['turn_id']]}{event['delta']}"
    return turns


def finished_turns(events: Iterable[call_client.Message]) -> dict[object, object]:
    return {
        call_client.field(event, "turn", "id"): call_client.field(
            event, "turn", "transcript"
        )
        for event in events
        if event["type"] == "turn.done"
    }


class _Client:
    def __init__(self, script: scripts.Script, *, has_audio: bool = True) -> None:
        self._has_audio = has_audio
        started = events.SessionStarted("rtc_u0_1", expires_at=1_800_000_000)
        self._conversation = conversation.Conversation(
            script, main.RandomIdGenerator(), started
        )
        self.events: list[call_client.Message] = []

    def send(self, message: call_client.Message) -> None:
        self._conversation.receive(openai_messages.decode(message))

    def tick(self, count: int, *, is_speaking: bool = False) -> None:
        hearing = conversation.Hearing(
            has_audio=self._has_audio, is_speaking=is_speaking
        )
        for _ in range(count):
            emitted = self._conversation.tick(hearing)
            self.events.extend(openai_messages.encode(event) for event in emitted)

    def tick_until(self, is_true: Callable[[], bool]) -> None:
        for _ in range(_MOST_TICKS):
            if is_true():
                return
            self.tick(1)
        pytest.fail("The conversation never got there.")

    def of_kind(self, kind: str) -> list[call_client.Message]:
        return [event for event in self.events if event["type"] == kind]


def replay_first_call() -> list[call_client.Message]:
    real = recorded("result-during-small-talk")
    request, small_talk = (
        str(call_client.field(event, "turn", "transcript"))
        for event in real
        if event["type"] == "turn.done"
        and call_client.field(event, "turn", "role") == "user"
    )
    acknowledgement, answer = (
        str(call_client.field(event, "turn", "transcript"))
        for event in real
        if event["type"] == "turn.done"
        and call_client.field(event, "turn", "role") == "assistant"
    )
    small_answer, _, spoken_result = answer.partition(" I also")
    progress, result, _ = recorded("result-during-small-talk", "sent")
    [script] = control_messages.parse_scripts(
        {
            "scripts": [
                {
                    "steps": [
                        {"do": "wait_for_speech"},
                        {"do": "transcribe", "text": request},
                        {"do": "wait_for_silence"},
                        {"do": "hand_over", "say": acknowledgement},
                        {"do": "transcribe", "text": small_talk, "wait": False},
                        {"do": "wait", "seconds": 3.6},
                        {"do": "say", "text": small_answer, "over_user": True},
                    ],
                    "results": [{"do": "speak", "say": f"I also{spoken_result}"}],
                }
            ]
        }
    )
    client = _Client(script)
    client.tick(5, is_speaking=True)
    client.tick_until(lambda: len(client.of_kind("turn.created")) == 2)
    delegation = call_client.field(
        client.of_kind("delegation.created")[0], "item", "id"
    )
    client.send({**progress, "delegation_item_id": delegation})
    client.tick_until(
        lambda: "how do I" in spoken_by(client.events, "input_transcript")
    )
    client.send({**result, "delegation_item_id": delegation})
    client.tick_until(lambda: len(client.of_kind("turn.done")) == 4)
    client.send({"type": "session.close"})
    client.tick_until(lambda: client.of_kind("session.closed") != [])
    return client.events


class TestFirstRecordedCall:
    def test_should_replay_with_the_same_messages_in_the_same_order(self) -> None:
        real = recorded("result-during-small-talk")

        fake = replay_first_call()

        assert outline(fake) == outline(real)
        assert list(finished_turns(fake).values()) == list(
            finished_turns(real).values()
        )
        assert shapes(fake) == shapes(real)
        assert turns_from_pieces(fake) == finished_turns(fake)


def appended_at(name: str) -> list[tuple[int, call_client.Message]]:
    log = json.loads((RECORDINGS / f"{name}.json").read_text())
    return [
        (round(entry["at"] * 1000 / conversation.TICK_MS), entry["data"])
        for entry in log
        if entry["kind"] == "sent" and entry["data"]["type"].endswith(".append")
    ]


def spoken_between_appends(name: str) -> list[str]:
    log = json.loads((RECORDINGS / f"{name}.json").read_text())
    spoken: list[str] = []
    for entry in log:
        message = entry["data"]
        if entry["kind"] == "sent" and message["type"].endswith(".append"):
            spoken.append("")
        if entry["kind"] == "event" and message["type"] == "output_transcript.added":
            spoken[-1:] = [f"{piece}{message['item']['text']}" for piece in spoken[-1:]]
    return spoken


class TestResultsOfRecordedCalls:
    @pytest.mark.parametrize(
        ("name", "keywords"),
        [
            ("later-results-never-spoken", ["Canto", "tram", "Rain"]),
            (
                "skipped-result-told-again",
                ["Canto", "tram", "tram"],
            ),
            (
                "told-result-not-repeated",
                ["Canto", "Canto", "tram", "tram"],
            ),
        ],
    )
    def test_should_speak_the_same_results_as_the_real_voice(
        self,
        name: str,
        keywords: list[str],
    ) -> None:
        real = [
            keyword in text
            for keyword, text in zip(
                keywords, spoken_between_appends(name), strict=False
            )
        ]
        script = scripts.Script(
            steps=(scripts.Transcribe("Find me a table."), scripts.HandOver(say=""))
        )
        client = _Client(script)
        ticks = 0
        ends: list[int] = []
        for at, message in appended_at(name)[: len(keywords)]:
            client.tick(at - ticks)
            ticks = at
            ends.append(len(client.events))
            [created] = client.of_kind("delegation.created")
            delegation = call_client.field(created, "item", "id")
            client.send({**message, "delegation_item_id": delegation})
        client.tick(40)
        ends.append(len(client.events))

        actual = [
            keyword in spoken_by(client.events[start:end], "output_transcript")
            for keyword, (start, end) in zip(
                keywords, itertools.pairwise(ends), strict=True
            )
        ]

        assert actual == real

    def test_should_close_a_call_without_audio_like_the_real_one(self) -> None:
        client = _Client(scripts.Script(steps=()), has_audio=False)

        client.tick(150)

        real = recorded("no-audio-expires")
        assert outline(client.events) == outline(real)
        assert client.events[-1] == real[-1]

    def test_should_reject_a_long_text_like_the_real_one(self) -> None:
        [real] = [
            event
            for event in recorded("text-over-the-limit")
            if event["type"] == "error"
        ]
        [(_, too_long)] = appended_at("text-over-the-limit")
        client = _Client(scripts.Script(steps=()))

        client.send(too_long)
        client.tick(1)

        [error] = client.of_kind("error")
        assert {**error, "event_id": real["event_id"]} == real

    def test_should_take_turns_like_an_interrupted_call(self) -> None:
        real = recorded("result-interrupted")
        told, retold = (message for _, message in appended_at("result-interrupted"))
        client = _Client(
            scripts.Script(
                steps=(scripts.Transcribe("Find me a table."), scripts.HandOver())
            )
        )

        client.tick_until(lambda: len(client.of_kind("turn.done")) == 2)
        client.send(told)
        client.tick_until(
            lambda: "8:15" in spoken_by(client.events, "output_transcript")
        )
        client.tick(9, is_speaking=True)
        client.tick(10)
        client.send(retold)
        client.tick_until(lambda: len(client.of_kind("turn.done")) == 5)

        assert turn_order(client.events) == turn_order(real)


@pytest.mark.parametrize(
    "path", sorted(RECORDINGS.glob("*.json")), ids=lambda p: p.stem
)
def test_should_record_every_turn_as_the_sum_of_its_pieces(path: pathlib.Path) -> None:
    real = recorded(path.stem)

    assert turns_from_pieces(real) == finished_turns(real)
