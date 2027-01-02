from __future__ import annotations

import re
from typing import TYPE_CHECKING

from apollo_fake_voice import json_fields
from apollo_fake_voice.skydive import conversation, desk, orders, pictures

if TYPE_CHECKING:
    from collections.abc import Mapping

    from apollo_fake_voice.json_fields import JsonObject

CHANNEL_ID = 0

_PLATFORMS = {"macos", "windows"}
_MAX_CONTEXT_BYTES = 32_768
_MAX_TEXT_BYTES = 8_192
_PICTURE_SIZE = re.compile(r"Screen: (\d+)x(\d+)\. ")
_CLEAR_AUDIO = "audio_clear"
_SUCCEEDED = "succeeded"
_STATUSES = {_SUCCEEDED, "failed", "skipped"}
_CODE = re.compile(r"[a-z][a-z0-9._-]{0,31}")

# An offer can only add to the keys of its platform.
_KEYS = {
    "macos": [
        "backspace",
        "cmd",
        "ctrl",
        "delete",
        "down",
        "end",
        "enter",
        "escape",
        "fn",
        "home",
        "left",
        "option",
        "pagedown",
        "pageup",
        "right",
        "shift",
        "space",
        "tab",
        "up",
    ],
    "windows": [
        "alt",
        "backspace",
        "ctrl",
        "delete",
        "down",
        "end",
        "enter",
        "escape",
        "home",
        "left",
        "pagedown",
        "pageup",
        "right",
        "shift",
        "space",
        "tab",
        "up",
        "win",
    ],
}
_MORE_KEYS = [f"f{number}" for number in range(1, 13)]
_SPOTLIGHT = "spotlight"
_MORE_HOTKEYS = [
    "mission_control",
    "screenshot",
    "show_desktop",
    "space_left",
    "space_right",
]
_DRAWING = ["ink", "annotations.clear"]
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
    if message.get("type") == _CLEAR_AUDIO:
        return conversation.Report()
    event_id = message.get("event_id")
    if not isinstance(event_id, str) or not event_id:
        return conversation.Invalid()
    try:
        return _parse_event(message, event_id)
    except json_fields.InvalidPayloadError:
        return conversation.Invalid(event_id)


def _parse_event(message: JsonObject, event_id: str) -> conversation.ClientEvent:
    match message.get("type"):
        case "telemetry.report":
            return conversation.Report()
        case "input.text.append":
            _parse_text(message)
            return conversation.Input(event_id)
        case "computer.command.results":
            return conversation.CommandResults(event_id, _parse_results(message))
        case "session.close":
            return conversation.Close(event_id)
        case "tool.result.submit":
            return conversation.ToolResult(event_id, _parse_tool_result(message))
        case kind:
            msg = f"Unknown event type {kind!r}."
            raise json_fields.InvalidPayloadError(msg)


def _parse_text(message: JsonObject) -> None:
    text = json_fields.read_text(message, "text")
    if len(text.encode()) > _MAX_TEXT_BYTES:
        msg = f"'text' must have at most {_MAX_TEXT_BYTES} bytes."
        raise json_fields.InvalidPayloadError(msg)


def _parse_results(message: JsonObject) -> tuple[orders.Result, ...]:
    raw_results = json_fields.as_list(message.get("results"), "results")
    return tuple(
        _parse_result(json_fields.as_object(raw, "results")) for raw in raw_results
    )


def _parse_result(raw: JsonObject) -> orders.Result:
    status = _parse_status(raw)
    code = json_fields.read_optional_text(raw, "code")
    is_explained = code is not None and _CODE.fullmatch(code) is not None
    if is_explained == (status == _SUCCEEDED):
        msg = "Exactly a result that did not succeed needs a 'code'."
        raise json_fields.InvalidPayloadError(msg)
    return orders.Result(json_fields.read_text(raw, "command_id"), status, code=code)


def _parse_tool_result(message: JsonObject) -> orders.Result:
    output = message.get("output")
    if not isinstance(output, str):
        msg = "'output' must be a string."
        raise json_fields.InvalidPayloadError(msg)
    call_id = json_fields.read_text(message, "call_id")
    return orders.Result(call_id, _parse_status(message), output=output)


def _parse_status(source: JsonObject) -> str:
    status = json_fields.read_text(source, "status")
    if status not in _STATUSES:
        msg = f"'status' must be one of {sorted(_STATUSES)}."
        raise json_fields.InvalidPayloadError(msg)
    return status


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
            message = "Expected a valid computer-profile event."
            fields = _error("invalid_event", message, client_event_id)
        case conversation.ResultRejected(
            client_event_id=client_event_id, code=code, message=message
        ):
            kind = "error"
            fields = _error(code, message, client_event_id)
        case conversation.Ordered(batch_seq=batch_seq, updates=updates):
            kind = "computer.commands"
            fields = {
                "batch_seq": batch_seq,
                "updates": [_format_update(update) for update in updates],
            }
        case conversation.ToolCalled():
            kind = "tool.call"
            fields = {
                "call_id": event.call_id,
                "name": event.name,
                "arguments": event.arguments,
                "input_video_capture_ntp_ms": event.picture_ntp_ms,
            }
        case conversation.Closed(reason=reason, client_event_id=client_event_id):
            kind = "session.closed"
            fields = {"reason": reason, **_caused_by(client_event_id)}
        case conversation.Scripted(message=message):
            return {"event_id": event_id, **message}
    return {"event_id": event_id, "type": kind, **fields}


def _error(code: str, message: str, client_event_id: str | None) -> dict[str, object]:
    return {
        "error": {
            "type": "invalid_request_error",
            "code": code,
            "message": message,
            "param": None,
            **_caused_by(client_event_id),
        }
    }


def _caused_by(client_event_id: str | None) -> dict[str, str]:
    return {} if client_event_id is None else {"client_event_id": client_event_id}


def _format_update(update: orders.Update) -> dict[str, object]:
    match update:
        case orders.Begin():
            return {
                "op": "begin",
                "command_id": update.command_id,
                "command_type": update.kind,
                "input_video_capture_ntp_ms": update.picture_ntp_ms,
                **({} if update.preview is None else {"preview": update.preview}),
            }
        case orders.Append():
            return {
                "op": "delta",
                "command_id": update.command_id,
                "field": "text",
                "append": update.text,
            }
        case orders.Ready():
            return {
                "op": "ready",
                "command_id": update.command_id,
                "input_video_capture_ntp_ms": update.picture_ntp_ms,
                "command": update.command,
            }


def _created(session_id: str, session: JsonObject) -> dict[str, object]:
    computer = json_fields.as_object(session.get("computer"), "computer")
    keyboard = json_fields.as_object(computer.get("keyboard", {}), "keyboard")
    drawing = json_fields.as_object(computer.get("drawing", {}), "drawing")
    timing = json_fields.as_object(computer.get("timing", {}), "timing")
    return {
        "id": session_id,
        "computer": {
            "platform": computer.get("platform"),
            "keyboard": _keyboard(computer.get("platform"), keyboard),
            "drawing": {
                "style_profile": "ink",
                "supported": _known(drawing, "supported", _DRAWING),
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


def _keyboard(platform: object, wished: JsonObject) -> dict[str, object]:
    is_mac = platform == "macos"
    hotkeys = _known(wished, "symbolic_hotkeys", _MORE_HOTKEYS) if is_mac else []
    return {
        "layout": "en-US",
        "keys": [*_KEYS[str(platform)], *_known(wished, "keys", _MORE_KEYS)],
        "symbolic_hotkeys": [_SPOTLIGHT, *hotkeys] if is_mac else [],
    }


def _known(source: JsonObject, name: str, known: list[str]) -> list[str]:
    wished = json_fields.as_list(source.get(name, []), name)
    return [item for item in known if item in wished]
