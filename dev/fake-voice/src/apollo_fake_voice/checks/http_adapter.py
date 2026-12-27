from __future__ import annotations

import http
from typing import TYPE_CHECKING

from aiohttp import web

from apollo_fake_voice import json_fields
from apollo_fake_voice.calls import chatgpt_errors, scripts
from apollo_fake_voice.checks import chatgpt_messages, control_messages, desk

if TYPE_CHECKING:
    from collections.abc import Iterable

CHECKS_PATH = "/backend-api/codex/responses"


def routes(check_desk: desk.CheckDesk) -> Iterable[web.RouteDef]:
    handlers = _Handlers(check_desk)
    return (
        web.post(CHECKS_PATH, handlers.check),
        web.post("/_control/checks", handlers.queue),
        web.get("/_control/checks", handlers.checks),
    )


class _Handlers:
    def __init__(self, check_desk: desk.CheckDesk) -> None:
        self._desk = check_desk

    async def check(self, request: web.Request) -> web.Response:
        asked = chatgpt_messages.parse_request(
            json_fields.parse_object(await request.read()),
            chatgpt_errors.describe_headers(request.headers),
        )
        check = await self._desk.check(asked)
        match check.failure:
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
            body=chatgpt_messages.format_stream(check),
            content_type="text/event-stream",
        )

    async def queue(self, request: web.Request) -> web.Response:
        payload = json_fields.parse_object(await request.read())
        queued = self._desk.enqueue(control_messages.parse_checks(payload))
        return web.json_response({"queued": queued})

    async def checks(self, _request: web.Request) -> web.Response:
        return web.json_response(control_messages.format_checks(self._desk.asked))
