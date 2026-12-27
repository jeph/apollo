from __future__ import annotations

import json
from typing import TYPE_CHECKING

from apollo_fake_voice import json_fields
from apollo_fake_voice.checks import desk

if TYPE_CHECKING:
    from collections.abc import Mapping

    from apollo_fake_voice.json_fields import JsonObject

_VERDICTS = {"told", "outcome_told"}
_COMPLETED = {"type": "response.completed", "response": {"output": []}}


def parse_request(
    payload: JsonObject, headers: Mapping[str, object]
) -> desk.AskedCheck:
    if payload.get("store") is not False or payload.get("stream") is not True:
        msg = "A check needs store=false and stream=true."
        raise json_fields.InvalidPayloadError(msg)
    json_fields.read_text(payload, "instructions")
    _require_verdict(payload)
    words = _only(_only(payload, "input"), "content")
    if words.get("type") != "input_text":
        msg = "'content' must be an input_text."
        raise json_fields.InvalidPayloadError(msg)
    return desk.AskedCheck(
        model=json_fields.read_text(payload, "model"),
        asked=json_fields.read_text(words, "text"),
        headers=headers,
    )


def _only(source: JsonObject, name: str) -> JsonObject:
    items = json_fields.as_list(source.get(name), name)
    if len(items) != 1:
        msg = f"'{name}' must have one item."
        raise json_fields.InvalidPayloadError(msg)
    return json_fields.as_object(items[0], name)


def _require_verdict(payload: JsonObject) -> None:
    source = payload
    for name in ("text", "format", "schema", "properties"):
        source = json_fields.as_object(source.get(name), name)
    if source.keys().isdisjoint(_VERDICTS):
        msg = f"'properties' must have one of {sorted(_VERDICTS)}."
        raise json_fields.InvalidPayloadError(msg)


def format_stream(check: desk.Check) -> bytes:
    written = json.dumps(_output(check))
    middle = len(written) // 2
    events = [
        {"type": "response.created", "response": {"output": []}},
        {"type": "response.output_text.delta", "delta": written[:middle]},
    ]
    if not isinstance(check.failure, desk.BrokenOff):
        events += [
            {"type": "response.output_text.delta", "delta": written[middle:]},
            _COMPLETED,
        ]
    return "".join(
        f"event: {event['type']}\ndata: {json.dumps(event)}\n\n" for event in events
    ).encode()


def _output(check: desk.Check) -> dict[str, object]:
    return {
        "missing": [] if check.is_told else ["all of it"],
        "told": check.is_told,
        "to_do": "",
        "outcome_told": check.is_told,
        "to_do_told": check.is_told,
    }
