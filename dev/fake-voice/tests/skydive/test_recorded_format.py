from __future__ import annotations

import itertools
import json
import pathlib
from typing import TYPE_CHECKING

import pytest

from apollo_fake_voice.skydive import (
    conversation,
    pictures,
    scripts,
    skydive_messages,
)
from tests.calls import skydive_survey

if TYPE_CHECKING:
    from collections.abc import Iterator

type Json = skydive_survey.Json

RECORDINGS = pathlib.Path(__file__).parents[2] / "recordings" / "skydive"

_ANSWERS = {"input.accepted", "session.closed"}

every_recording = pytest.mark.parametrize(
    "path", sorted(RECORDINGS.glob("*.json")), ids=lambda path: path.stem
)


class Ids:
    def __init__(self) -> None:
        self._numbers = itertools.count(1)

    def next_id(self, prefix: str) -> str:
        return f"my_{prefix}_{next(self._numbers)}"


def step_of(data: Json) -> scripts.Step | None:
    match data:
        case {"type": "computer.commands", "updates": updates}:
            ready = [update for update in updates if update["op"] == "ready"]
            commands = tuple(update["command"] for update in ready)
            return scripts.Order(commands=commands) if commands else None
        case {"type": "tool.call", "name": name, "arguments": arguments}:
            return scripts.CallTool(name=name, arguments=arguments)
        case _:
            return None


def ready_ids(data: Json) -> list[str]:
    if data["type"] == "tool.call":
        return [data["call_id"]]
    return [
        update["command_id"] for update in data["updates"] if update["op"] == "ready"
    ]


def without_ids(data: Json) -> Json:
    stripped = dict.fromkeys(("event_id", "batch_seq", "call_id"), None)
    shape = {**data, **{name: None for name in stripped if name in data}}
    if "updates" in data:
        shape["updates"] = [
            {**update, "command_id": None, "input_video_capture_ntp_ms": None}
            for update in data["updates"]
            if update["op"] == "ready"
        ]
    if "input_video_capture_ntp_ms" in data:
        shape["input_video_capture_ntp_ms"] = None
    return shape


def translated(data: Json, ids: dict[str, str]) -> Json:
    text = json.dumps(data)
    for recorded, mine in ids.items():
        text = text.replace(f'"{recorded}"', f'"{mine}"')
    translation: Json = json.loads(text)
    return translation


class Replay:
    def __init__(self, steps: list[scripts.Step]) -> None:
        cued = [part for step in steps for part in (scripts.WaitForCue(), step)]
        created = conversation.SessionCreated(
            "rtc_u0_1", {"computer": {"platform": "windows"}}
        )
        seen = pictures.Pictures(pictures.Size(698, 1568))
        self._ids = Ids()
        self._talk = conversation.Conversation(
            scripts.Script(tuple(cued)), self._ids, seen, created
        )
        list(self.events())

    def events(self) -> Iterator[Json]:
        for event in self._talk.tick(0.0):
            yield skydive_messages.encode(event, self._ids.next_id("event"))

    def cued(self) -> list[Json]:
        self._talk.cue()
        return list(self.events())

    def told(self, message: Json) -> list[Json]:
        self._talk.receive(skydive_messages.decode(message))
        return list(self.events())


@every_recording
def test_should_speak_and_listen_like_the_real_one(path: pathlib.Path) -> None:
    messages = [
        (entry["kind"], entry["data"])
        for entry in skydive_survey.entries_of(path)
        if entry["kind"] != "problem"
    ]
    steps = [
        step for kind, data in messages if kind == "event" and (step := step_of(data))
    ]
    replay = Replay(steps)
    ids: dict[str, str] = {}
    accepted: list[object] = []
    recorded: list[object] = [
        data["client_event_id"] for _, data in messages if data["type"] in _ANSWERS
    ]

    for kind, data in messages:
        if kind == "sent":
            for answer in replay.told(translated(data, ids)):
                assert answer["type"] in _ANSWERS, answer
                accepted.append(answer["client_event_id"])
        elif step_of(data) is not None:
            [said] = replay.cued()
            ids.update(zip(ready_ids(data), ready_ids(said), strict=True))
            assert without_ids(said) == without_ids(data)

    assert accepted == recorded


@pytest.mark.parametrize(
    "name", ["ink-in-many-pieces", "type-in-pieces-then-escape", "ink-in-blue"]
)
def test_should_split_a_text_as_recorded(name: str) -> None:
    updates = list(
        skydive_survey.updates_of(
            skydive_survey.entries_of(RECORDINGS / f"{name}.json")
        )
    )
    commands = tuple(update["command"] for update in updates if update["op"] == "ready")
    batches = Replay([scripts.Order(commands=commands, in_pieces=True)]).cued()
    mine = [update for batch in batches for update in batch["updates"]]

    def shapes(seen: list[Json]) -> list[tuple[str, ...]]:
        kinds = [(update["op"], *sorted(update)) for update in seen]
        return [kind for kind, _ in itertools.groupby(kinds)]

    assert shapes(mine)[0] == shapes(updates)[0]
    assert set(shapes(mine)) <= set(shapes(updates))
    assert [update["command"] for update in mine if update["op"] == "ready"] == list(
        commands
    )
    assert [batch["batch_seq"] for batch in batches] == list(range(1, len(batches) + 1))
