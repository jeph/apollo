from __future__ import annotations

import http
from typing import TYPE_CHECKING

from aiohttp import web

from apollo_fake_voice import json_fields
from apollo_fake_voice.calls import chatgpt_errors, scripts
from apollo_fake_voice.looks import chatgpt_messages, control_messages, desk

if TYPE_CHECKING:
    from collections.abc import Iterable

LOOKS_PATH = "/backend-api/codex/responses"


def routes(look_desk: desk.LookDesk) -> Iterable[web.RouteDef]:
    handlers = _Handlers(look_desk)
    return (
        web.post(LOOKS_PATH, handlers.look),
        web.post("/_control/looks", handlers.queue),
        web.get("/_control/looks", handlers.looks),
    )


class _Handlers:
    def __init__(self, look_desk: desk.LookDesk) -> None:
        self._desk = look_desk

    async def look(self, request: web.Request) -> web.Response:
        asked = chatgpt_messages.parse_request(
            json_fields.parse_object(await request.read()),
            chatgpt_errors.describe_headers(request.headers),
        )
        look = await self._desk.look(asked)
        match look.failure:
            case scripts.NotSignedIn():
                return chatgpt_errors.not_signed_in()
            case scripts.UsedUp() as used_up:
                return web.json_response(
                    chatgpt_errors.used_up_body(self._desk.usage_of(used_up)),
                    status=http.HTTPStatus.TOO_MANY_REQUESTS,
                )
            case desk.Refused(message=message):
                return web.json_response(
                    {"error": {"message": message}},
                    status=http.HTTPStatus.BAD_REQUEST,
                )
        return web.Response(
            body=chatgpt_messages.format_stream(look),
            content_type="text/event-stream",
        )

    async def queue(self, request: web.Request) -> web.Response:
        payload = json_fields.parse_object(await request.read())
        queued = self._desk.enqueue(control_messages.parse_looks(payload))
        return web.json_response({"queued": queued})

    async def looks(self, _request: web.Request) -> web.Response:
        return web.json_response(control_messages.format_looks(self._desk.asked))
