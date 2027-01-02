from __future__ import annotations

import collections
import itertools
import json
import pathlib
import re
from typing import TYPE_CHECKING

import pytest

from tests.calls import skydive_survey

if TYPE_CHECKING:
    from collections.abc import Iterator

RECORDINGS = pathlib.Path(__file__).parents[2] / "recordings" / "skydive"
SEEN_IN_ALL_SESSIONS = pathlib.Path(__file__).with_name("skydive_seen.json")

_UNANSWERED = {
    "apollo-confirm": 1,
    "apollo-confirm-cancelled": 1,
    "apollo-stopped": 21,
    "apollo-touched": 1,
}
_MADE_UP_ID = re.compile(r"(event|sent|cmd|call|check|submission)_\d+|rtc_u0_1")
_PRIVATE = re.compile(
    r"[\w.+-]+@[\w-]+"
    r"|://"
    r"|\b\d{1,3}(\.\d{1,3}){3}\b"
    r"|\b[0-9a-f]{1,4}(:[0-9a-f]{0,4}){3,}"
    r"|\b[\w-]+\.(com|net|org|io|dev|app|local|lan|home|internal)\b"
    r"|\b(candidate|fingerprint|ice-ufrag|ice-pwd|bearer|authorization)\b"
    r"|[A-Za-z0-9+/=-]{24,}",
    re.IGNORECASE,
)

every_recording = pytest.mark.parametrize(
    "path", sorted(RECORDINGS.glob("*.json")), ids=lambda path: path.stem
)


def ids_in(value: object) -> Iterator[object]:
    if isinstance(value, dict):
        for name, item in value.items():
            if name == "id" or str(name).endswith("_id"):
                yield item
            yield from ids_in(item)
    if isinstance(value, list):
        for item in value:
            yield from ids_in(item)


def test_should_contain_exactly_what_occurred_in_all_real_sessions() -> None:
    seen = json.loads(SEEN_IN_ALL_SESSIONS.read_text())

    assert set(skydive_survey.survey(RECORDINGS)) == set(seen)


@every_recording
def test_should_answer_every_command_tool_and_input_once(path: pathlib.Path) -> None:
    asked: collections.Counter[str] = collections.Counter()
    answered: collections.Counter[str] = collections.Counter()
    for entry in skydive_survey.entries_of(path):
        match entry["data"]:
            case {"type": "computer.commands", "updates": updates}:
                asked.update(
                    update["command_id"]
                    for update in updates
                    if update["op"] == "ready"
                    and update["command"]["type"] != "computer.hangup"
                )
            case {"type": "computer.command.results", "results": results}:
                answered.update(result["command_id"] for result in results)
            case {"type": "tool.call", "call_id": call_id}:
                asked[call_id] += 1
            case {"type": "tool.result.submit", "call_id": call_id, "event_id": sent}:
                answered[call_id] += 1
                asked[sent] += 1
            case {"type": "input.text.append", "event_id": sent}:
                asked[sent] += 1
            case {"type": "input.accepted", "client_event_id": sent} if sent in asked:
                answered[sent] += 1
        assert answered <= asked

    assert (asked - answered).total() == _UNANSWERED.get(path.stem, 0)
    assert set(asked.values()) == {1}


@every_recording
def test_should_keep_the_order_of_time_and_batches(path: pathlib.Path) -> None:
    entries = skydive_survey.entries_of(path)
    times = [entry["at"] for entry in entries]
    batches = [
        entry["data"]["batch_seq"] for entry in entries if "batch_seq" in entry["data"]
    ]

    assert times == sorted(times)
    assert all(after == before + 1 for before, after in itertools.pairwise(batches))


@every_recording
def test_should_contain_nothing_private(path: pathlib.Path) -> None:
    text = path.read_text()
    ids = ids_in(skydive_survey.entries_of(path))

    assert [found[0] for found in _PRIVATE.finditer(text)] == []
    assert [item for item in ids if not _MADE_UP_ID.fullmatch(str(item))] == []
