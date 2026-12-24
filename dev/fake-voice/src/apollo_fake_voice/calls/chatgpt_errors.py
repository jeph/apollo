from __future__ import annotations

import http
from typing import TYPE_CHECKING

from aiohttp import web

from apollo_fake_voice.calls import desk

if TYPE_CHECKING:
    from collections.abc import Mapping

PLAN = "pro"

_SECRET_HEADERS = ("Authorization", "ChatGPT-Account-Id")
_PLAIN_HEADERS = ("OpenAI-Alpha",)
_NOT_SIGNED_IN = {
    "code": "token_expired",
    "message": "Provided authentication token is expired.",
}


def describe_headers(headers: Mapping[str, str]) -> dict[str, object]:
    return {
        **{name.lower(): name in headers for name in _SECRET_HEADERS},
        **{name.lower(): headers.get(name) for name in _PLAIN_HEADERS},
    }


def not_signed_in() -> web.Response:
    return web.json_response(
        {
            "error": {**_NOT_SIGNED_IN, "type": None, "param": None},
            "status": http.HTTPStatus.UNAUTHORIZED,
            "detail": _NOT_SIGNED_IN,
        },
        status=http.HTTPStatus.UNAUTHORIZED,
    )


def used_up_body(usage: desk.Usage) -> dict[str, object]:
    return {
        "error": {
            "type": "usage_limit_reached",
            "message": "The usage limit has been reached",
            "plan_type": PLAN,
            "resets_at": usage.resets_at,
            "eligible_promo": None,
            "limit_window_minutes": desk.USAGE_WINDOW_SECONDS // 60,
            "resets_in_seconds": usage.resets_in_seconds,
        }
    }
