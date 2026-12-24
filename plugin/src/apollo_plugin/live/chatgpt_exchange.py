from __future__ import annotations

import dataclasses
import json
import logging
import re
from typing import TYPE_CHECKING, Protocol

from apollo_plugin.live import domain

if TYPE_CHECKING:
    from collections.abc import Mapping

USED_UP_MESSAGE = "The voice allowance of your ChatGPT plan is used up."
_BUSY_MESSAGE = "ChatGPT is limiting calls right now. Try again later."
_MAX_REFUSAL_BYTES = 64 * 1024

SUCCESS = range(200, 300)
_REFUSALS = range(400, 500)
_UNAUTHORIZED = 401
_TOO_MANY_REQUESTS = 429
_USAGE_LIMIT_REACHED = "usage_limit_reached"

_ERROR_CODE = re.compile(r"[a-z_]{1,64}")
_UNSAFE_NOTICE = re.compile(r"@|[A-Za-z0-9_\-.=/+]{24,}")

_LOGGER = logging.getLogger(__name__)


@dataclasses.dataclass(frozen=True)
class Route:
    path: str
    timeout_seconds: float
    max_reply_bytes: int
    headers: Mapping[str, str] = dataclasses.field(default_factory=dict)


@dataclasses.dataclass(frozen=True)
class Reply:
    status: int
    location: str | None = dataclasses.field(repr=False)
    body: bytes = dataclasses.field(repr=False)


class Exchange(Protocol):
    def post(self, route: Route, request: Mapping[str, object]) -> Reply: ...


def identity_headers(hermes_version: str) -> dict[str, str]:
    return {
        "User-Agent": f"HermesAgent/{hermes_version}",
        "originator": "hermes-agent",
    }


def refusal(reply: Reply, now_ms: int, *, refused_message: str) -> domain.LiveError:
    body = _json_object(reply.body)
    error = _object(body.get("error"))
    code = _error_code(error)
    _LOGGER.warning("ChatGPT refused Live (status %d, code %s)", reply.status, code)
    if reply.status == _UNAUTHORIZED:
        return domain.NotSignedInError()
    if reply.status == _TOO_MANY_REQUESTS:
        notice = _notice(body)
        if code != _USAGE_LIMIT_REACHED:
            return domain.RefusedError(notice or _BUSY_MESSAGE)
        return used_up(_resets_at_ms(error, now_ms), notice)
    if reply.status in _REFUSALS:
        return domain.RefusedError(refused_message)
    return domain.UnavailableError()


def used_up(resets_at_ms: int | None, notice: str | None = None) -> domain.LiveError:
    if resets_at_ms is None:
        return domain.RefusedError(notice or USED_UP_MESSAGE)
    return domain.UsedUpError(resets_at_ms=resets_at_ms, message=notice)


def _resets_at_ms(error: dict[str, object], now_ms: int) -> int | None:
    match error:
        case {"resets_at": int(seconds)} if seconds > 0:
            return seconds * 1000
        case {"resets_in_seconds": int(seconds)} if seconds > 0:
            return now_ms + seconds * 1000
        case _:
            return None


def _error_code(error: dict[str, object]) -> str | None:
    for field in ("type", "code"):
        value = error.get(field)
        if isinstance(value, str) and _ERROR_CODE.fullmatch(value):
            return value
    return None


def _notice(body: dict[str, object]) -> str | None:
    description = _object(body.get("voice_limit_message")).get("description")
    if not isinstance(description, str):
        return None
    notice = " ".join(description.split())
    if not notice.isprintable() or _UNSAFE_NOTICE.search(notice):
        return None
    return notice or None


def _json_object(raw: bytes) -> dict[str, object]:
    if len(raw) > _MAX_REFUSAL_BYTES:
        return {}
    try:
        return _object(json.loads(raw))
    except (ValueError, RecursionError):
        return {}


def _object(value: object) -> dict[str, object]:
    if not isinstance(value, dict):
        return {}
    return {str(key): item for key, item in value.items()}
