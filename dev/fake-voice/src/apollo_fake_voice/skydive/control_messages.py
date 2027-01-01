from __future__ import annotations

import dataclasses
from typing import TYPE_CHECKING, TypedDict

from apollo_fake_voice import json_fields
from apollo_fake_voice.calls import control_messages
from apollo_fake_voice.skydive import scripts

if TYPE_CHECKING:
    from collections.abc import Iterable

    from apollo_fake_voice.json_fields import JsonObject
    from apollo_fake_voice.skydive import desk, orders, pictures


def parse_scripts(payload: JsonObject) -> tuple[scripts.Script, ...]:
    json_fields.reject_unknown_fields(payload, {"scripts"})
    return tuple(
        _parse_script(json_fields.as_object(item, "scripts"))
        for item in json_fields.as_list(payload.get("scripts"), "scripts")
    )


def _parse_script(source: JsonObject) -> scripts.Script:
    json_fields.reject_unknown_fields(source, {"steps", "refuse"})
    raw_steps = json_fields.as_list(source.get("steps", []), "steps")
    refusal = source.get("refuse")
    return scripts.Script(
        steps=tuple(json_fields.as_kind(item, "steps", _STEPS) for item in raw_steps),
        refusal=None
        if refusal is None
        else json_fields.as_kind(
            refusal, "refuse", control_messages.REFUSALS, tag="as"
        ),
    )


class _Decision(TypedDict):
    seen_ago: float | None
    delay: float


def _parse_decision(source: JsonObject) -> _Decision:
    names_no_picture = "seen_ago" in source and source["seen_ago"] is None
    return {
        "seen_ago": None
        if names_no_picture
        else json_fields.read_seconds(source, "seen_ago", 0.0),
        "delay": json_fields.read_seconds(source, "delay", 0.0),
    }


def _parse_order(source: JsonObject) -> scripts.Order:
    raw_commands = json_fields.as_list(source.get("commands"), "commands")
    commands = tuple(json_fields.as_object(item, "commands") for item in raw_commands)
    for command in commands:
        if not json_fields.read_text(command, "type").startswith(_COMMANDS):
            msg = f"The 'type' of a command must start with {_COMMANDS!r}."
            raise json_fields.InvalidPayloadError(msg)
    return scripts.Order(
        commands=commands,
        in_pieces=json_fields.read_flag(source, "in_pieces", default=False),
        **_parse_decision(source),
    )


def _parse_call_tool(source: JsonObject) -> scripts.CallTool:
    return scripts.CallTool(
        name=json_fields.read_text(source, "name"),
        arguments=json_fields.as_object(source.get("arguments", {}), "arguments"),
        **_parse_decision(source),
    )


def _parse_send(source: JsonObject) -> scripts.Send:
    message = json_fields.as_object(source.get("message"), "message")
    json_fields.read_text(message, "type")
    return scripts.Send(message)


def _parse_end(source: JsonObject) -> scripts.End:
    reason = json_fields.read_optional_text(source, "reason")
    return scripts.End() if reason is None else scripts.End(reason)


_COMMANDS = "computer."
_DECISION = {"seen_ago", "delay"}
_STEPS: json_fields.Kinds[scripts.Step] = {
    "wait_for_picture": (
        {"after"},
        lambda source: scripts.WaitForPicture(
            json_fields.read_seconds(source, "after", scripts.DEFAULT_PICTURE_AFTER)
        ),
    ),
    "wait_for_input": (set(), lambda _: scripts.WaitForInput()),
    "wait_for_results": (set(), lambda _: scripts.WaitForResults()),
    "wait_for_cue": (set(), lambda _: scripts.WaitForCue()),
    "wait": (
        {"seconds"},
        lambda source: scripts.Wait(json_fields.read_seconds(source, "seconds")),
    ),
    "order": ({"commands", "in_pieces", *_DECISION}, _parse_order),
    "call_tool": ({"name", "arguments", *_DECISION}, _parse_call_tool),
    "send": ({"message"}, _parse_send),
    "end": ({"reason"}, _parse_end),
    "drop": (set(), lambda _: scripts.Drop()),
}


def format_sessions(sessions: Iterable[desk.Session]) -> dict[str, object]:
    return {"sessions": [_format_session(session) for session in sessions]}


def _format_session(session: desk.Session) -> dict[str, object]:
    return {
        **control_messages.format_record(session),
        "headers": dict(session.offer.headers),
        "platform": session.offer.platform,
        "session": session.offer.session,
        "pictures": _format_summary(session.pictures),
        "commands": [
            {"id": task.id, "command": task.what, **_format_result(task.result)}
            for task in session.conversation.commands.values()
        ],
        "tools": [
            {"id": task.id, **task.what, **_format_result(task.result)}
            for task in session.conversation.tools.values()
        ],
    }


def _format_result(result: orders.Result | None) -> dict[str, object]:
    if result is None:
        return {"status": None}
    details = {"code": result.code, "output": result.output}
    return {
        "status": result.status,
        **{name: value for name, value in details.items() if value is not None},
    }


def _format_summary(seen: pictures.Pictures) -> dict[str, object]:
    return {
        "promised": dataclasses.asdict(seen.promised),
        "count": len(seen.seen),
        "wrong_size": seen.wrong_size,
        "undated": seen.undated,
        "out_of_order": seen.out_of_order,
        "latest": _format_picture(seen.seen[-1]) if seen.seen else None,
    }


def format_pictures(seen: pictures.Pictures) -> dict[str, object]:
    return {"pictures": [_format_picture(picture) for picture in seen.seen]}


def _format_picture(picture: pictures.Picture) -> dict[str, object]:
    return {
        "at": picture.at,
        **dataclasses.asdict(picture.size),
        "arrived_ntp_ms": picture.arrived_ntp_ms,
        "taken_ntp_ms": picture.taken_ntp_ms,
    }
