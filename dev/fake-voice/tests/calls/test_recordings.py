from __future__ import annotations

import json
import pathlib
from typing import TYPE_CHECKING

import pytest

from tests.calls import phone as phones

if TYPE_CHECKING:
    from collections.abc import Iterable

RECORDINGS = pathlib.Path(__file__).parents[2] / "recordings"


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


async def replay_first_call() -> list[phones.Message]:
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
    async with phones.phone_at_fake() as phone:
        await phone.queue(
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
        )
        await phone.call()
        await phone.speak()
        delegation = await phone.hand_off()
        await phone.wait_until(
            lambda: "look" in spoken_by(phone.events, "output_transcript")
        )
        await phone.wait_for("turn.created", 2)
        phone.send({**progress, "delegation_item_id": delegation})
        await phone.wait_until(
            lambda: "how do I" in spoken_by(phone.events, "input_transcript")
        )
        phone.send({**result, "delegation_item_id": delegation})
        await phone.wait_for_turns("assistant", 2)
        phone.send({"type": "session.close"})
        await phone.wait_for("session.closed")
        return phone.events


class TestFirstRecordedCall:
    async def test_should_replay_with_the_same_messages_in_the_same_order(
        self,
    ) -> None:
        real = recorded("result-during-small-talk")

        fake = await replay_first_call()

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
    events = recorded(path.stem)

    assert turns_from_pieces(events) == finished_turns(events)
