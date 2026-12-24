from __future__ import annotations

import asyncio
import dataclasses
import json
import logging
import re
import urllib.parse
from typing import TYPE_CHECKING, Protocol

from apollo_plugin.live import domain, voice_prompt

if TYPE_CHECKING:
    from collections.abc import Callable, Mapping

DEFAULT_MODEL = "gpt-live-1.2-codex"
MODEL_SETTING = "live_model"
DEFAULT_VOICE = "juniper"

CALL_PATH = "/backend-api/codex/realtime/calls?intent=quicksilver&architecture=avas"
MAX_REPLY_BYTES = domain.MAX_SDP_LENGTH
REQUEST_TIMEOUT_SECONDS = 20.0
START_TIMEOUT_SECONDS = 30.0

USED_UP_MESSAGE = "The voice allowance of your ChatGPT plan is used up."
_BUSY_MESSAGE = "ChatGPT is limiting calls right now. Try again later."
_REFUSED_MESSAGE = "ChatGPT refused the call."

_SUCCESS = range(200, 300)
_REFUSALS = range(400, 500)
_UNAUTHORIZED = 401
_TOO_MANY_REQUESTS = 429
_USAGE_LIMIT_REACHED = "usage_limit_reached"

_CALL_ID = re.compile(r"[A-Za-z0-9_-]{1,128}")
_ERROR_CODE = re.compile(r"[a-z_]{1,64}")
_UNSAFE_NOTICE = re.compile(r"@|[A-Za-z0-9_\-.=/+]{24,}")

_LOGGER = logging.getLogger(__name__)


@dataclasses.dataclass(frozen=True)
class Reply:
    status: int
    location: str | None = dataclasses.field(repr=False)
    body: bytes = dataclasses.field(repr=False)


class CallExchange(Protocol):
    def post(self, request: Mapping[str, object]) -> Reply: ...


def call_headers(hermes_version: str) -> dict[str, str]:
    return {
        "OpenAI-Alpha": "quicksilver=v2",
        "User-Agent": f"HermesAgent/{hermes_version}",
        "originator": "hermes-agent",
    }


def read_model(get_setting: Callable[[str], object]) -> str:
    setting = get_setting(MODEL_SETTING)
    if isinstance(setting, str) and (model := setting.strip()):
        return model
    return DEFAULT_MODEL


class ChatGptCalls:
    def __init__(
        self,
        exchange: CallExchange,
        *,
        model: Callable[[], str],
        now_ms: Callable[[], int],
        timeout_seconds: float = START_TIMEOUT_SECONDS,
    ) -> None:
        self._exchange = exchange
        self._model = model
        self._now_ms = now_ms
        self._timeout_seconds = timeout_seconds

    async def start(self, offer: domain.Offer) -> domain.Call:
        request = {"sdp": offer.sdp, "session": _session(self._model(), offer.voice)}
        try:
            async with asyncio.timeout(self._timeout_seconds):
                reply = await asyncio.to_thread(self._exchange.post, request)
        except TimeoutError:
            _LOGGER.warning("Live call did not start in time")
            raise domain.UnavailableError from None
        if reply.status in _SUCCESS:
            return _call(reply)
        raise _refusal(reply, self._now_ms())


def _session(model: str, voice: str | None) -> dict[str, object]:
    instructions = voice_prompt.INSTRUCTIONS
    return {
        "model": model,
        "instructions": instructions,
        "audio": {"output": {"voice": voice or DEFAULT_VOICE}},
        "delegation": {"type": "client"},
        # The voice may ignore `instructions` on their own.
        "initial_items": [
            {
                "type": "message",
                "role": "developer",
                "content": [{"type": "input_text", "text": instructions}],
            }
        ],
    }


def _call(reply: Reply) -> domain.Call:
    if len(reply.body) > MAX_REPLY_BYTES:
        _LOGGER.warning("Live call answer is too large")
        raise domain.UnavailableError
    answer_sdp = reply.body.decode("utf-8", "replace")
    if not answer_sdp.startswith("v=0"):
        _LOGGER.warning("Live call answer is not SDP")
        raise domain.UnavailableError
    path = urllib.parse.urlsplit(reply.location or "").path
    call_id = path.rstrip("/").rpartition("/")[2]
    if not _CALL_ID.fullmatch(call_id):
        _LOGGER.warning("Live call answer has no call ID")
        raise domain.UnavailableError
    return domain.Call(call_id=call_id, answer_sdp=answer_sdp)


def _refusal(reply: Reply, now_ms: int) -> domain.LiveError:
    body = _json_object(reply.body)
    error = _object(body.get("error"))
    code = _error_code(error)
    _LOGGER.warning("Live call refused (status %d, code %s)", reply.status, code)
    if reply.status == _UNAUTHORIZED:
        return domain.NotSignedInError()
    if reply.status == _TOO_MANY_REQUESTS:
        notice = _notice(body)
        if code != _USAGE_LIMIT_REACHED:
            return domain.RefusedError(notice or _BUSY_MESSAGE)
        return used_up(_resets_at_ms(error, now_ms), notice)
    if reply.status in _REFUSALS:
        return domain.RefusedError(_REFUSED_MESSAGE)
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
    if len(raw) > MAX_REPLY_BYTES:
        return {}
    try:
        return _object(json.loads(raw))
    except (ValueError, RecursionError):
        return {}


def _object(value: object) -> dict[str, object]:
    if not isinstance(value, dict):
        return {}
    return {str(key): item for key, item in value.items()}
