from __future__ import annotations

import http
from typing import TYPE_CHECKING

from aiohttp import web

from apollo_fake_voice import json_fields
from apollo_fake_voice.calls import chatgpt_errors, control_messages, desk, sound
from apollo_fake_voice.looks import http_adapter as looks_http_adapter

if TYPE_CHECKING:
    from aiohttp.typedefs import Handler

    from apollo_fake_voice.looks import desk as looks_desk

CALLS_PATH = "/backend-api/codex/realtime/calls"
USAGE_PATH = "/backend-api/wham/usage"

_REQUIRED_QUERY = {"intent": "quicksilver", "architecture": "avas"}
_MAX_REQUEST_BYTES = 2 * 1024 * 1024
_SECONDS_PER_UNIT = {"day": 86_400, "hour": 3_600, "minute": 60}


def create_app(
    voice_desk: desk.VoiceDesk, look_desk: looks_desk.LookDesk
) -> web.Application:
    handlers = _Handlers(voice_desk, look_desk)
    app = web.Application(
        middlewares=[_errors_as_json], client_max_size=_MAX_REQUEST_BYTES
    )
    app.add_routes(
        [
            web.get("/health", handlers.health),
            web.post(CALLS_PATH, handlers.start_call),
            web.get(USAGE_PATH, handlers.usage),
            web.post("/_control/queue", handlers.queue),
            web.post("/_control/usage", handlers.set_usage),
            web.post("/_control/reset", handlers.reset),
            web.post("/_control/cue", handlers.cue),
            web.get("/_control/calls", handlers.calls),
            web.get("/_control/calls/{call_id}/audio", handlers.audio),
            *looks_http_adapter.routes(look_desk),
        ]
    )
    return app


@web.middleware
async def _errors_as_json(
    request: web.Request,
    handler: Handler,
) -> web.StreamResponse:
    try:
        return await handler(request)
    except web.HTTPException as error:
        return _error(error.status, f"{error.reason}: {request.method} {request.path}")
    except (json_fields.InvalidPayloadError, desk.InvalidOfferError) as error:
        return _error(http.HTTPStatus.BAD_REQUEST, str(error))
    except desk.UnknownCallError as error:
        return _error(http.HTTPStatus.NOT_FOUND, str(error))
    except (desk.NoMediaPortError, desk.HungUpWhileStartingError) as error:
        return _error(http.HTTPStatus.SERVICE_UNAVAILABLE, str(error))


def _error(status: int, message: str) -> web.Response:
    return web.json_response({"error": {"message": message}}, status=status)


class _Handlers:
    def __init__(
        self, voice_desk: desk.VoiceDesk, look_desk: looks_desk.LookDesk
    ) -> None:
        self._desk = voice_desk
        self._look_desk = look_desk

    async def health(self, _request: web.Request) -> web.Response:
        return web.json_response({"status": "ok"})

    async def start_call(self, request: web.Request) -> web.Response:
        for name, value in _REQUIRED_QUERY.items():
            if request.query.get(name) != value:
                msg = f"The query needs {name}={value}."
                raise json_fields.InvalidPayloadError(msg)
        payload = json_fields.parse_object(await request.read())
        offer = desk.Offer(
            sdp=json_fields.read_text(payload, "sdp"),
            session=json_fields.as_object(payload.get("session"), "session"),
            headers=chatgpt_errors.describe_headers(request.headers),
        )
        match await self._desk.start(offer):
            case desk.Answered(call_id=call_id, sdp=answer):
                return web.Response(
                    status=http.HTTPStatus.CREATED,
                    text=answer,
                    content_type="application/sdp",
                    headers={"Location": f"/v1/live/{call_id}"},
                )
            case desk.RefusedAsUsedUp() as refused:
                return web.json_response(
                    _used_up_body(refused), status=http.HTTPStatus.TOO_MANY_REQUESTS
                )
            case desk.RefusedAsNotSignedIn():
                return chatgpt_errors.not_signed_in()

    async def usage(self, _request: web.Request) -> web.Response:
        return web.json_response(_usage_body(self._desk.usage()))

    async def queue(self, request: web.Request) -> web.Response:
        payload = json_fields.parse_object(await request.read())
        queued = self._desk.enqueue(control_messages.parse_scripts(payload))
        return web.json_response({"queued": queued})

    async def set_usage(self, request: web.Request) -> web.Response:
        payload = json_fields.parse_object(await request.read())
        self._desk.set_allowance(control_messages.parse_allowance(payload))
        return web.json_response(_usage_body(self._desk.usage()))

    async def reset(self, _request: web.Request) -> web.Response:
        self._look_desk.reset()
        await self._desk.reset()
        return web.json_response({"status": "reset"})

    async def cue(self, _request: web.Request) -> web.Response:
        return web.json_response({"call_id": self._desk.cue().id})

    async def calls(self, _request: web.Request) -> web.Response:
        return web.json_response(control_messages.format_calls(self._desk.calls))

    async def audio(self, request: web.Request) -> web.Response:
        call = self._desk.find_call(request.match_info["call_id"])
        wav = sound.to_wav(bytes(call.heard.recording))
        return web.Response(body=wav, content_type="audio/wav")


def _used_up_body(refused: desk.RefusedAsUsedUp) -> dict[str, object]:
    usage = refused.usage
    description = refused.voice_limit_message or (
        f"Voice is unavailable until usage resets in {_duration(usage)}."
    )
    return {
        **chatgpt_errors.used_up_body(usage),
        "voice_limit_message": {
            "title": "Limit reached",
            "description_markdown": description,
            "buttons": [{"title": "Got it", "action": "ok", "style": "primary"}],
            "banner_info": None,
            "analytics_properties": {"reason": "premium_usage_limit_reached"},
            "description": description,
            "actions": ["ok"],
        },
    }


def _duration(usage: desk.Usage) -> str:
    for unit, seconds in _SECONDS_PER_UNIT.items():
        count = usage.resets_in_seconds // seconds
        if count:
            return f"{count} {unit}{'' if count == 1 else 's'}"
    return "less than a minute"


def _usage_body(usage: desk.Usage) -> dict[str, object]:
    is_used_up = usage.used_percent >= desk.USED_UP_PERCENT
    return {
        "plan_type": chatgpt_errors.PLAN,
        "rate_limit": {
            "allowed": not is_used_up,
            "limit_reached": is_used_up,
            "primary_window": {
                "used_percent": usage.used_percent,
                "limit_window_seconds": desk.USAGE_WINDOW_SECONDS,
                "reset_after_seconds": usage.resets_in_seconds,
                "reset_at": usage.resets_at,
            },
            "secondary_window": None,
        },
        "code_review_rate_limit": None,
        "additional_rate_limits": None,
        "model_usage": {},
        "credits": {
            "has_credits": False,
            "unlimited": False,
            "overage_limit_reached": False,
            "balance": "0",
        },
    }
