from __future__ import annotations

from typing import TYPE_CHECKING

from apollo_fake_voice import json_fields
from apollo_fake_voice.calls import control_messages
from apollo_fake_voice.checks import desk

if TYPE_CHECKING:
    from collections.abc import Iterable

    from apollo_fake_voice.json_fields import JsonObject


def parse_checks(payload: JsonObject) -> tuple[desk.Check, ...]:
    json_fields.reject_unknown_fields(payload, {"checks"})
    return tuple(
        _parse_check(json_fields.as_object(item, "checks"))
        for item in json_fields.as_list(payload.get("checks"), "checks")
    )


def _parse_check(source: JsonObject) -> desk.Check:
    json_fields.reject_unknown_fields(source, {"told", "delay", "refuse"})
    refusal = source.get("refuse")
    return desk.Check(
        is_told=json_fields.read_flag(source, "told", default=False),
        delay_seconds=json_fields.read_seconds(source, "delay", default=0),
        failure=None
        if refusal is None
        else json_fields.as_kind(refusal, "refuse", _FAILURES, tag="as"),
    )


def _parse_refused(source: JsonObject) -> desk.Refused:
    message = json_fields.read_optional_text(source, "message")
    return desk.Refused() if message is None else desk.Refused(message)


_FAILURES: json_fields.Kinds[desk.Failure] = {
    **control_messages.REFUSALS,
    "refused": ({"message"}, _parse_refused),
    "broken_off": (set(), lambda _: desk.BrokenOff()),
}


def format_checks(asked: Iterable[desk.AskedCheck]) -> dict[str, object]:
    return {
        "checks": [
            {
                "model": check.model,
                "asked": check.asked,
                "headers": dict(check.headers),
            }
            for check in asked
        ]
    }
