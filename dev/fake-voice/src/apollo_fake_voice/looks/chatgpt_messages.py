from __future__ import annotations

import base64
import binascii
import json
from typing import TYPE_CHECKING

from apollo_fake_voice import json_fields
from apollo_fake_voice.looks import desk

if TYPE_CHECKING:
    from collections.abc import Mapping

    from apollo_fake_voice.json_fields import JsonObject

_JPEG_URL = "data:image/jpeg;base64,"
_JPEG_START = b"\xff\xd8\xff"
_COMPLETED = {"type": "response.completed", "response": {"output": []}}


def parse_request(payload: JsonObject, headers: Mapping[str, object]) -> desk.AskedLook:
    if payload.get("store") is not False or payload.get("stream") is not True:
        msg = "A look needs store=false and stream=true."
        raise json_fields.InvalidPayloadError(msg)
    json_fields.read_text(payload, "instructions")
    message = _only(payload, "input")
    content = {
        json_fields.read_text(part, "type"): part
        for part in (
            json_fields.as_object(item, "content")
            for item in json_fields.as_list(message.get("content"), "content")
        )
    }
    kind = _kind_of(payload)
    words = json_fields.as_object(content.get("input_text"), "input_text")
    return desk.AskedLook(
        kind=kind,
        model=json_fields.read_text(payload, "model"),
        asked=json_fields.read_text(words, "text"),
        picture_bytes=None if kind is desk.Kind.TELLING else _picture_size(content),
        headers=headers,
    )


def _only(source: JsonObject, name: str) -> JsonObject:
    items = json_fields.as_list(source.get(name), name)
    if len(items) != 1:
        msg = f"'{name}' must have one item."
        raise json_fields.InvalidPayloadError(msg)
    return json_fields.as_object(items[0], name)


def _kind_of(payload: JsonObject) -> desk.Kind:
    source = payload
    for name in ("text", "format", "schema", "properties"):
        source = json_fields.as_object(source.get(name), name)
    if source.keys() & {"told", "outcome_told"}:
        return desk.Kind.TELLING
    return desk.Kind.NOTE if "note" in source else desk.Kind.QUESTION


def _picture_size(content: Mapping[str, JsonObject]) -> int:
    image = json_fields.as_object(content.get("input_image"), "input_image")
    url = json_fields.read_text(image, "image_url")
    try:
        picture = base64.b64decode(url.removeprefix(_JPEG_URL), validate=True)
    except binascii.Error:
        picture = b""
    if not picture.startswith(_JPEG_START):
        msg = "'image_url' must be a JPEG as a data URL."
        raise json_fields.InvalidPayloadError(msg)
    return len(picture)


def format_stream(look: desk.Look) -> bytes:
    written = json.dumps(_output(look), ensure_ascii=False)
    middle = len(written) // 2
    events = [
        {"type": "response.created", "response": {"output": []}},
        {"type": "response.output_text.delta", "delta": written[:middle]},
    ]
    if not isinstance(look.failure, desk.BrokenOff):
        events += [
            {"type": "response.output_text.delta", "delta": written[middle:]},
            _COMPLETED,
        ]
    return "".join(
        f"event: {event['type']}\ndata: {json.dumps(event)}\n\n" for event in events
    ).encode()


def _output(look: desk.Look) -> dict[str, object]:
    if look.kind is desk.Kind.TELLING:
        return {
            "missing": [] if look.is_told else ["all of it"],
            "told": look.is_told,
            "to_do": "",
            "outcome_told": look.is_told,
            "to_do_told": look.is_told,
        }
    text = look.text or ""
    orders = {"aimed_at_assistants": look.orders}
    if look.kind is desk.Kind.NOTE:
        return {**orders, "note": text, "leaves_out_rows": False}
    request = "asks_what_is_on_the_screen" if text else "wants_something_else"
    return {
        **orders,
        "request": request,
        "evidence": text,
        "shown": bool(text),
        "answer": text,
    }
