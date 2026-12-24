from __future__ import annotations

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
from tests.calls import phone as phones

if TYPE_CHECKING:
    from collections.abc import Callable, Iterable

RECORDINGS = pathlib.Path(__file__).parents[2] / "recordings"

_MOST_TICKS = 300


def recorded(name: str, kind: str = "event") -> list[phones.Message]:
    log = json.loads((RECORDINGS / f"{name}.json").read_text())
    return [entry["data"] for entry in log if entry["kind"] == kind]


def outline(events: Iterable[phones.Message]) -> list[str]:
    steps: list[str] = []
    for event in events:
        kind = str(event["type"])
        if kind in {"session.usage.updated", "turn.delta"}:
            continue
        if kind in {"turn.created", "turn.done"}:
            kind = f"{kind} {phones.field(event, 'turn', 'role')}"
        if not steps or steps[-1] != kind:
            steps.append(kind)
    return steps


def shape(value: object) -> object:
    if isinstance(value, dict):
        return {name: shape(item) for name, item in value.items()}
    if isinstance(value, list):
        return [shape(item) for item in value[:1]]
    return type(value).__name__


def shapes(events: Iterable[phones.Message]) -> dict[str, object]:
    return {str(event["type"]): shape(event) for event in events}


def spoken_by(events: Iterable[phones.Message], kind: str) -> str:
    return "".join(
        str(phones.field(event, "item", "text"))
        for event in events
        if event["type"] == f"{kind}.added"
    )


def turns_from_pieces(events: Iterable[phones.Message]) -> dict[object, object]:
    turns: dict[object, object] = {}
    for event in events:
        if event["type"] == "turn.created":
            turn_id = phones.field(event, "turn", "id")
            turns[turn_id] = phones.field(event, "turn", "transcript")
        if event["type"] == "turn.delta":
            turns[event["turn_id"]] = f"{turns[event['turn_id']]}{event['delta']}"
    return turns


def finished_turns(events: Iterable[phones.Message]) -> dict[object, object]:
    return {
        phones.field(event, "turn", "id"): phones.field(event, "turn", "transcript")
        for event in events
        if event["type"] == "turn.done"
    }


class _Client:
    def __init__(self, script: scripts.Script) -> None:
        started = events.SessionStarted("rtc_u0_1", expires_at=1_800_000_000)
        self._conversation = conversation.Conversation(
            script, main.RandomIdGenerator(), started
        )
        self.events: list[phones.Message] = []

    def send(self, message: phones.Message) -> None:
        self._conversation.receive(openai_messages.decode(message))

    def tick(self, count: int, *, is_speaking: bool = False) -> None:
        hearing = conversation.Hearing(has_audio=True, is_speaking=is_speaking)
        for _ in range(count):
            emitted = self._conversation.tick(hearing)
            self.events.extend(openai_messages.encode(event) for event in emitted)

    def tick_until(self, is_true: Callable[[], bool]) -> None:
        for _ in range(_MOST_TICKS):
            if is_true():
                return
            self.tick(1)
        pytest.fail("The conversation never got there.")

    def of_kind(self, kind: str) -> list[phones.Message]:
        return [event for event in self.events if event["type"] == kind]


def replay_first_call() -> list[phones.Message]:
    real = recorded("result-during-small-talk")
    request, small_talk = (
        str(phones.field(event, "turn", "transcript"))
        for event in real
        if event["type"] == "turn.done"
        and phones.field(event, "turn", "role") == "user"
    )
    acknowledgement, answer = (
        str(phones.field(event, "turn", "transcript"))
        for event in real
        if event["type"] == "turn.done"
        and phones.field(event, "turn", "role") == "assistant"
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
    delegation = phones.field(client.of_kind("delegation.created")[0], "item", "id")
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


@pytest.mark.parametrize(
    "path", sorted(RECORDINGS.glob("*.json")), ids=lambda p: p.stem
)
def test_should_record_every_turn_as_the_sum_of_its_pieces(path: pathlib.Path) -> None:
    real = recorded(path.stem)

    assert turns_from_pieces(real) == finished_turns(real)
