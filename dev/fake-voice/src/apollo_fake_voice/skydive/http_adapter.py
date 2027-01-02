from __future__ import annotations

import http
from typing import TYPE_CHECKING

from aiohttp import web

from apollo_fake_voice import json_fields
from apollo_fake_voice.calls import chatgpt_errors, scripts, sound
from apollo_fake_voice.calls import desk as calls_desk
from apollo_fake_voice.skydive import control_messages, desk, skydive_messages

if TYPE_CHECKING:
    from collections.abc import Iterable

    from apollo_fake_voice.skydive import pictures

SESSIONS_PATH = "/realtime/sd"

_CONTROL = "/_control/skydive"
_ONE_SESSION = f"{_CONTROL}/sessions/{{session_id}}"


def routes(skydive_desk: desk.SkydiveDesk) -> Iterable[web.RouteDef]:
    handlers = _Handlers(skydive_desk)
    return (
        web.post(SESSIONS_PATH, handlers.start),
        web.post(f"{_CONTROL}/queue", handlers.queue),
        web.post(f"{_CONTROL}/cue", handlers.cue),
        web.get(f"{_CONTROL}/sessions", handlers.sessions),
        web.get(f"{_ONE_SESSION}/pictures", handlers.pictures),
        web.get(f"{_ONE_SESSION}/pictures/first.png", handlers.first_picture),
        web.get(f"{_ONE_SESSION}/pictures/latest.png", handlers.latest_picture),
        web.get(f"{_ONE_SESSION}/audio", handlers.audio),
    )


class _Handlers:
    def __init__(self, skydive_desk: desk.SkydiveDesk) -> None:
        self._desk = skydive_desk

    async def start(self, request: web.Request) -> web.Response:
        offer = skydive_messages.parse_offer(
            json_fields.parse_object(await request.read()),
            chatgpt_errors.describe_headers(request.headers),
        )
        match await self._desk.start(offer):
            case calls_desk.Answered(call_id=session_id, sdp=sdp):
                return web.json_response(
                    skydive_messages.format_answer(offer, session_id, sdp),
                    status=http.HTTPStatus.CREATED,
                )
            case scripts.UsedUp() as used_up:
                return web.json_response(
                    chatgpt_errors.used_up_body(self._desk.usage_of(used_up)),
                    status=http.HTTPStatus.TOO_MANY_REQUESTS,
                )
            case scripts.NotSignedIn():
                return chatgpt_errors.not_signed_in()

    async def queue(self, request: web.Request) -> web.Response:
        payload = json_fields.parse_object(await request.read())
        queued = self._desk.enqueue(control_messages.parse_scripts(payload))
        return web.json_response({"queued": queued})

    async def cue(self, _request: web.Request) -> web.Response:
        return web.json_response({"session_id": self._desk.cue().id})

    async def sessions(self, _request: web.Request) -> web.Response:
        return web.json_response(control_messages.format_sessions(self._desk.sessions))

    async def pictures(self, request: web.Request) -> web.Response:
        session = self._find(request)
        return web.json_response(control_messages.format_pictures(session.pictures))

    async def first_picture(self, request: web.Request) -> web.Response:
        return _show(self._find(request).pictures.first_image)

    async def latest_picture(self, request: web.Request) -> web.Response:
        return _show(self._find(request).pictures.latest_image)

    async def audio(self, request: web.Request) -> web.Response:
        wav = sound.to_wav(bytes(self._find(request).heard.recording))
        return web.Response(body=wav, content_type="audio/wav")

    def _find(self, request: web.Request) -> desk.Session:
        return self._desk.find_session(request.match_info["session_id"])


def _show(image: pictures.Image | None) -> web.Response:
    if image is None:
        raise web.HTTPNotFound
    return web.Response(body=image.to_png(), content_type="image/png")
