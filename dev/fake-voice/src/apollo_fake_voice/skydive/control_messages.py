from __future__ import annotations

import dataclasses
from typing import TYPE_CHECKING

from apollo_fake_voice import json_fields
from apollo_fake_voice.calls import control_messages
from apollo_fake_voice.skydive import scripts

if TYPE_CHECKING:
    from collections.abc import Iterable

    from apollo_fake_voice.json_fields import JsonObject
    from apollo_fake_voice.skydive import desk, pictures


def parse_scripts(payload: JsonObject) -> tuple[scripts.Script, ...]:
    json_fields.reject_unknown_fields(payload, {"scripts"})
    return tuple(
        _parse_script(json_fields.as_object(item, "scripts"))
        for item in json_fields.as_list(payload.get("scripts"), "scripts")
    )


def _parse_script(source: JsonObject) -> scripts.Script:
    json_fields.reject_unknown_fields(source, {"refuse"})
    refusal = source.get("refuse")
    return scripts.Script(
        refusal=None
        if refusal is None
        else json_fields.as_kind(
            refusal, "refuse", control_messages.REFUSALS, tag="as"
        ),
    )


def format_sessions(sessions: Iterable[desk.Session]) -> dict[str, object]:
    return {"sessions": [_format_session(session) for session in sessions]}


def _format_session(session: desk.Session) -> dict[str, object]:
    return {
        **control_messages.format_record(session),
        "headers": dict(session.offer.headers),
        "platform": session.offer.platform,
        "session": session.offer.session,
        "pictures": _format_summary(session.pictures),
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
