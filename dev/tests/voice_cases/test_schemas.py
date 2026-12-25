from __future__ import annotations

import json

import pytest

from apollo_dev.fakes import domain as fakes_domain
from apollo_dev.voice_cases import domain, schemas

_STEPS: list[dict[str, object]] = [
    {"do": "say", "text": "Hi", "answer": [["hello", "hi"]], "during": "voice"},
    {"do": "wait_for", "event": "hand_off", "count": 2},
    {"do": "note", "text": "still looking"},
    {"do": "wait", "seconds": 1.5},
    {"do": "screen", "event": "show", "picture": "chat.jpg"},
    {
        "do": "deliver",
        "kind": "result",
        "text": "Booked for 8.",
        "answers": 2,
        "facts": [["booked"], ["8"]],
        "during": "user",
    },
]


def _payload(*steps: dict[str, object]) -> str:
    case = {
        "name": "mine",
        "about": "My own case",
        "hand_offs": 2,
        "never": ["on screen"],
        "steps": steps,
    }
    return json.dumps({"cases": [case]})


class TestCases:
    def test_should_read_every_kind_of_step(self) -> None:
        assert schemas.parse_cases(_payload(*_STEPS)) == (
            domain.Case(
                name="mine",
                about="My own case",
                hand_offs=2,
                never=("on screen",),
                steps=(
                    domain.Say("Hi", (("hello", "hi"),), "voice"),
                    domain.WaitFor("hand_off", 2),
                    domain.Note("still looking"),
                    domain.Wait(1.5),
                    domain.Screen("show", "chat.jpg"),
                    domain.Deliver(
                        "result", (("booked",), ("8",)), "Booked for 8.", 2, "user"
                    ),
                ),
            ),
        )

    def test_should_refuse_a_misspelled_field(self) -> None:
        with pytest.raises(fakes_domain.SchemaError, match="secnds"):
            schemas.parse_cases(_payload({"do": "wait", "seconds": 1, "secnds": 2}))

    def test_should_read_the_built_in_cases(self) -> None:
        names = [case.name for case in schemas.built_in_cases()]

        assert len(names) == len(set(names)) > 0
