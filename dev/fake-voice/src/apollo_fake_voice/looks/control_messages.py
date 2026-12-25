from __future__ import annotations

from typing import TYPE_CHECKING

from apollo_fake_voice import json_fields
from apollo_fake_voice.calls import control_messages
from apollo_fake_voice.looks import desk

if TYPE_CHECKING:
    from collections.abc import Iterable

    from apollo_fake_voice.json_fields import JsonObject

_LOOK_FIELDS = {"for", "text", "orders", "told", "delay", "refuse"}


def parse_looks(payload: JsonObject) -> tuple[desk.Look, ...]:
    json_fields.reject_unknown_fields(payload, {"looks"})
    return tuple(
        _parse_look(json_fields.as_object(item, "looks"))
        for item in json_fields.as_list(payload.get("looks"), "looks")
    )


def _parse_look(source: JsonObject) -> desk.Look:
    json_fields.reject_unknown_fields(source, _LOOK_FIELDS)
    refusal = source.get("refuse")
    return desk.Look(
        kind=_parse_kind(json_fields.read_text(source, "for")),
        text=json_fields.read_optional_text(source, "text"),
        orders=json_fields.read_texts(source, "orders"),
        is_told=json_fields.read_flag(source, "told", default=False),
        delay_seconds=json_fields.read_seconds(source, "delay", default=0),
        failure=None
        if refusal is None
        else json_fields.as_kind(refusal, "refuse", _FAILURES, tag="as"),
    )


def _parse_kind(name: str) -> desk.Kind:
    try:
        return desk.Kind(name)
    except ValueError:
        msg = f"'for' must be one of {[kind.value for kind in desk.Kind]}."
        raise json_fields.InvalidPayloadError(msg) from None


def _parse_refused(source: JsonObject) -> desk.Refused:
    message = json_fields.read_optional_text(source, "message")
    return desk.Refused() if message is None else desk.Refused(message)


_FAILURES: json_fields.Kinds[desk.Failure] = {
    **control_messages.REFUSALS,
    "refused": ({"message"}, _parse_refused),
    "broken_off": (set(), lambda _: desk.BrokenOff()),
}


def format_looks(asked: Iterable[desk.AskedLook]) -> dict[str, object]:
    return {
        "looks": [
            {
                "for": look.kind.value,
                "model": look.model,
                "asked": look.asked,
                "picture_bytes": look.picture_bytes,
                "headers": dict(look.headers),
            }
            for look in asked
        ]
    }
