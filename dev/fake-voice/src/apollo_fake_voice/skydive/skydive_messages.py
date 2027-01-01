from __future__ import annotations

import re
from typing import TYPE_CHECKING

from apollo_fake_voice import json_fields
from apollo_fake_voice.skydive import conversation, desk, pictures

if TYPE_CHECKING:
    from collections.abc import Mapping

    from apollo_fake_voice.json_fields import JsonObject

CHANNEL_ID = 0

_PLATFORMS = {"macos", "windows"}
_MAX_CONTEXT_BYTES = 32_768
_MAX_TEXT_BYTES = 8_192
_PICTURE_SIZE = re.compile(r"Screen: (\d+)x(\d+)\. ")
_INPUTS = {"input.text.append", "tool.result.submit"}
_REPORTS = {"computer.command.results", "telemetry.report"}
_CLEAR_AUDIO = "audio_clear"

_CAPABILITIES = ["pointer", "keyboard", "drawing", "timing"]
_INK_COLORS = [
    "black",
    "blue",
    "cyan",
    "gray",
    "green",
    "orange",
    "primary",
    "purple",
    "red",
    "secondary",
    "white",
    "yellow",
]


def parse_offer(payload: JsonObject, headers: Mapping[str, object]) -> desk.Offer:
    session = json_fields.as_object(payload.get("session"), "session")
    transport = json_fields.as_object(payload.get("transport"), "transport")
    _require(session, "type", "skydive")
    _require(transport, "type", "webrtc")
    _require(transport, "dcid", CHANNEL_ID)
    _tool_names(session)
    return desk.Offer(
        sdp=json_fields.read_text(transport, "sdp"),
        platform=_parse_platform(session),
        picture_size=_parse_picture_size(json_fields.read_text(session, "context")),
        session=session,
        headers=headers,
    )


def _require(source: JsonObject, name: str, value: object) -> None:
    if source.get(name) != value:
        msg = f"{name!r} must be {value!r}."
        raise json_fields.InvalidPayloadError(msg)


def _parse_platform(session: JsonObject) -> str:
    computer = json_fields.as_object(session.get("computer"), "computer")
    platform = json_fields.read_text(computer, "platform")
    if platform not in _PLATFORMS:
        msg = f"'platform' must be one of {sorted(_PLATFORMS)}."
        raise json_fields.InvalidPayloadError(msg)
    return platform


def _parse_picture_size(context: str) -> pictures.Size:
    if len(context.encode()) > _MAX_CONTEXT_BYTES:
        msg = f"'context' must have at most {_MAX_CONTEXT_BYTES} bytes."
        raise json_fields.InvalidPayloadError(msg)
    promised = _PICTURE_SIZE.match(context)
    if promised is None:
        msg = "'context' must start with the size of the pictures."
        raise json_fields.InvalidPayloadError(msg)
    return pictures.Size(int(promised[1]), int(promised[2]))


def _tool_names(session: JsonObject) -> list[str]:
    tools = json_fields.as_list(session.get("tools", []), "tools")
    return [
        json_fields.read_text(json_fields.as_object(tool, "tools"), "name")
        for tool in tools
    ]


def format_answer(offer: desk.Offer, session_id: str, sdp: str) -> dict[str, object]:
    return {
        "session": {**offer.session, "id": session_id},
        "transport": {"type": "webrtc", "sdp": sdp},
    }


def decode(message: JsonObject) -> conversation.ClientEvent:
    kind = message.get("type")
    if kind == _CLEAR_AUDIO:
        return conversation.Report()
    event_id = message.get("event_id")
    if not isinstance(event_id, str) or not event_id:
        return conversation.Invalid()
    if kind in _REPORTS:
        return conversation.Report()
    text = message.get("text", "")
    is_too_long = isinstance(text, str) and len(text.encode()) > _MAX_TEXT_BYTES
    if kind not in _INPUTS or is_too_long:
        return conversation.Invalid(event_id)
    return conversation.Input(event_id)


def encode(event: conversation.Event, event_id: str) -> dict[str, object]:
    match event:
        case conversation.SessionCreated(session_id=session_id, session=session):
            kind = "session.created"
            fields: dict[str, object] = {"session": _created(session_id, session)}
        case conversation.InputAccepted(client_event_id=client_event_id):
            kind = "input.accepted"
            fields = {
                "client_event_id": client_event_id,
                "delivery": "inference_transport",
            }
        case conversation.EventRejected(client_event_id=client_event_id):
            kind = "error"
            fields = {
                "error": {
                    "type": "invalid_request_error",
                    "code": "invalid_event",
                    "message": "Expected a valid computer-profile event.",
                    "param": None,
                    "client_event_id": client_event_id,
                }
            }
    return {"event_id": event_id, "type": kind, **fields}


def _created(session_id: str, session: JsonObject) -> dict[str, object]:
    computer = json_fields.as_object(session.get("computer"), "computer")
    keyboard = json_fields.as_object(computer.get("keyboard", {}), "keyboard")
    timing = json_fields.as_object(computer.get("timing", {}), "timing")
    return {
        "id": session_id,
        "computer": {
            "platform": computer.get("platform"),
            "keyboard": {"layout": "en-US", **keyboard},
            "drawing": {
                "style_profile": "ink",
                "supported": ["ink"],
                "colors": _INK_COLORS,
            },
            "timing": {"sleep_mode": timing.get("sleep_mode")},
            "reasoning_effort": computer.get("reasoning_effort"),
            "previews": [],
            "capabilities": _CAPABILITIES,
            "command_extensions": computer.get("command_extensions", []),
        },
        "tools": _tool_names(session),
    }
