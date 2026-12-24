from __future__ import annotations

import re
from typing import TYPE_CHECKING, assert_never

from apollo_fake_voice import json_fields
from apollo_fake_voice.calls import events

if TYPE_CHECKING:
    from collections.abc import Mapping

MAX_APPEND_TOKENS = 500

_TOKEN = re.compile(r"[A-Za-z]{1,8}|[0-9]{1,3}|[^\sA-Za-z0-9]")
_CHANNELS = {"speakable", "commentary"}
_SUPPORTED = (
    "input_audio.pause",
    "input_audio.resume",
    "session.context.append",
    "delegation.context.append",
    "session.close",
)


class _InvalidFieldError(ValueError):
    def __init__(self, message: str, param: str) -> None:
        super().__init__(message)
        self.param = param


def encode(event: events.Event) -> dict[str, object]:
    encoded: dict[str, object]
    match event:
        case events.TranscriptAdded() | events.TurnCreated():
            encoded = _encode_opening_words(event)
        case events.TurnDelta():
            encoded = {
                "type": "turn.delta",
                "delta": event.delta,
                "end_ms": event.span.end_ms,
                "start_ms": event.span.start_ms,
                "turn_id": event.turn_id,
            }
        case events.TurnDone():
            encoded = {"type": "turn.done", "turn": _encode_turn(event)}
        case events.HandedOver():
            encoded = _encode_hand_over(event)
        case events.Appended():
            encoded = _encode_appended(event)
        case events.CommandRejected():
            encoded = _encode_rejection(event)
        case _:
            encoded = _encode_session_news(event)
    return encoded


def _encode_session_news(event: events.SessionNews) -> dict[str, object]:
    match event:
        case events.SessionStarted():
            return {
                "type": "session.started",
                "session": {
                    "id": event.session_id,
                    "status": "active",
                    "expires_at": event.expires_at,
                },
            }
        case events.InputPaused():
            return {"type": "input_audio.paused"}
        case events.InputResumed():
            return {"type": "input_audio.resumed"}
        case events.UsageUpdated():
            return {
                "type": "session.usage.updated",
                "usage": _encode_usage(event.audio_duration_ms),
                "usage_limit": {"status": None, "reset_seconds": None},
            }
        case events.SessionClosed():
            return {
                "type": "session.closed",
                "reason": event.reason,
                "usage": _encode_usage(event.audio_duration_ms),
            }
        case _:
            assert_never(event)


def _encode_opening_words(
    event: events.TranscriptAdded | events.TurnCreated,
) -> dict[str, object]:
    if isinstance(event, events.TurnCreated):
        return {"type": "turn.created", "turn": _encode_turn(event)}
    kind = "input_transcript" if event.role == "user" else "output_transcript"
    return {
        "type": f"{kind}.added",
        "end_ms": event.span.end_ms,
        "item": {"id": event.item_id, "type": kind, "text": event.text},
        "start_ms": event.span.start_ms,
    }


def _encode_turn(event: events.TurnCreated | events.TurnDone) -> dict[str, object]:
    return {
        "id": event.turn_id,
        "end_ms": event.span.end_ms,
        "role": event.role,
        "start_ms": event.span.start_ms,
        "transcript": event.transcript,
    }


def _encode_hand_over(event: events.HandedOver) -> dict[str, object]:
    return {
        "type": "delegation.created",
        "item": {
            "id": event.item_id,
            "type": "delegation",
            "content": [{"type": "input_text", "text": event.request}],
            "handoff_id": f"handoff_{event.handoff_number}",
            "target": "client",
            "user_bidi_turn_id": event.user_turn_id,
        },
        "offset_ms": event.offset_ms,
    }


def _encode_appended(event: events.Appended) -> dict[str, object]:
    span = {"end_ms": event.span.end_ms, "start_ms": event.span.start_ms}
    if event.delegation_id is None:
        return {"type": "session.context.appended", **span}
    return {
        "type": "delegation.context.appended",
        "delegation_item_id": event.delegation_id,
        **span,
    }


def _encode_rejection(event: events.CommandRejected) -> dict[str, object]:
    return {
        "type": "error",
        "event_id": event.event_id,
        "error": {
            "type": "invalid_request_error",
            "code": "invalid_value",
            "message": event.message,
            "param": event.param,
            "event_id": event.client_event_id,
        },
    }


def _encode_usage(audio_duration_ms: int) -> dict[str, object]:
    return {"audio_duration_ms": audio_duration_ms, "backend_model_usage": []}


def decode(message: Mapping[str, object]) -> events.Command:
    raw_event_id = message.get("event_id")
    client_event_id = raw_event_id if isinstance(raw_event_id, str) else None
    try:
        return _decode(message, client_event_id)
    except _InvalidFieldError as error:
        return events.Invalid(str(error), error.param, client_event_id)


def _decode(
    message: Mapping[str, object],
    client_event_id: str | None,
) -> events.Command:
    match message.get("type"):
        case "session.close":
            return events.Close()
        case "input_audio.pause":
            return events.PauseInput()
        case "input_audio.resume":
            return events.ResumeInput()
        case "session.context.append":
            delegation_id = None
        case "delegation.context.append":
            delegation_id = _read_delegation_id(message)
        case other:
            supported = ", ".join(f"'{name}'" for name in _SUPPORTED)
            problem = f"Invalid value: {other!r}. The fake voice supports {supported}."
            raise _InvalidFieldError(problem, "type")
    channel = message.get("channel")
    if channel is not None and channel not in _CHANNELS:
        problem = f"Invalid value: {channel!r}."
        raise _InvalidFieldError(problem, "channel")
    return events.Append(
        delegation_id=delegation_id,
        text=_read_content(message),
        is_speakable=channel != "commentary",
        client_event_id=client_event_id,
    )


def _read_delegation_id(message: Mapping[str, object]) -> str:
    try:
        return json_fields.read_text(message, "delegation_item_id")
    except json_fields.InvalidPayloadError as error:
        raise _InvalidFieldError(str(error), "delegation_item_id") from error


def _read_content(message: Mapping[str, object]) -> str:
    try:
        parts = json_fields.as_list(message.get("content"), "content")
        text = "".join(_read_part(part) for part in parts)
        json_fields.as_text(text, "content")
    except json_fields.InvalidPayloadError as error:
        raise _InvalidFieldError(str(error), "content") from error
    if len(_TOKEN.findall(text)) > MAX_APPEND_TOKENS:
        problem = f"Context append text must not exceed {MAX_APPEND_TOKENS} tokens."
        raise _InvalidFieldError(problem, "content")
    return text


def _read_part(part: object) -> str:
    fields = json_fields.as_object(part, "content")
    if fields.get("type") != "input_text":
        msg = "Each 'content' part must have the type 'input_text'."
        raise json_fields.InvalidPayloadError(msg)
    return json_fields.read_text(fields, "text")
