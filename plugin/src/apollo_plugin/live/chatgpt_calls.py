from __future__ import annotations

import asyncio
import dataclasses
import logging
import re
import urllib.parse
from typing import TYPE_CHECKING, Protocol

from apollo_plugin.live import (
    chatgpt_exchange,
    chatgpt_messages,
    domain,
    locality,
    voice_prompt,
)

if TYPE_CHECKING:
    from collections.abc import Callable, Mapping

DEFAULT_MODEL = "gpt-live-1.2-codex"
MODEL_SETTING = "live_model"
# The voices Codex and Hermes list for calls with a ChatGPT sign-in, and Flint,
# which only the ChatGPT account's own voice settings list.
VOICES = (
    "arbor",
    "breeze",
    "cove",
    "ember",
    "flint",
    "juniper",
    "maple",
    "sol",
    "spruce",
    "vale",
)
DEFAULT_VOICE = "juniper"

ROUTE = chatgpt_exchange.Route(
    path="/backend-api/codex/realtime/calls?intent=quicksilver&architecture=avas",
    timeout_seconds=20.0,
    max_reply_bytes=domain.MAX_SDP_LENGTH,
    headers={"OpenAI-Alpha": "quicksilver=v2"},
)
START_TIMEOUT_SECONDS = 30.0

_REFUSED_MESSAGE = "ChatGPT refused the call."
CALL_ID_PATTERN = r"^[A-Za-z0-9_-]{1,128}$"
_CALL_ID = re.compile(CALL_ID_PATTERN)

_LOGGER = logging.getLogger(__name__)


class CallExchange(chatgpt_exchange.Exchange, Protocol):
    def is_signed_in(self) -> bool | None: ...


class Caller:
    def __init__(
        self,
        exchange: chatgpt_exchange.Exchange,
        *,
        now_ms: Callable[[], int],
        timeout_seconds: float = START_TIMEOUT_SECONDS,
    ) -> None:
        self._exchange = exchange
        self._now_ms = now_ms
        self._timeout_seconds = timeout_seconds

    async def call(
        self, route: chatgpt_exchange.Route, request: Mapping[str, object]
    ) -> chatgpt_exchange.Reply:
        try:
            async with asyncio.timeout(self._timeout_seconds):
                reply = await asyncio.to_thread(self._exchange.post, route, request)
        except TimeoutError:
            _LOGGER.warning("Live call did not start in time")
            raise domain.UnavailableError from None
        if reply.status in chatgpt_exchange.SUCCESS:
            return reply
        raise chatgpt_exchange.refusal(
            reply, self._now_ms(), refused_message=_REFUSED_MESSAGE
        )


@dataclasses.dataclass(frozen=True)
class HermesSettings:
    home_time_zone: Callable[[], str | None]
    voice_instructions: Callable[[], str | None]


class ChatGptCalls:
    def __init__(
        self,
        exchange: CallExchange,
        *,
        model: Callable[[], str],
        hermes: HermesSettings,
        now_ms: Callable[[], int],
        timeout_seconds: float = START_TIMEOUT_SECONDS,
    ) -> None:
        self._exchange = exchange
        self._model = model
        self._hermes = hermes
        self._caller = Caller(exchange, now_ms=now_ms, timeout_seconds=timeout_seconds)

    async def start(self, offer: domain.Offer) -> domain.Call:
        instructions = voice_prompt.instructions(
            agent_name=offer.agent_name,
            language=locality.known_language(offer.language),
            time_zone=locality.known_time_zone(offer.time_zone)
            or self._hermes.home_time_zone(),
            voice_instructions=self._hermes.voice_instructions(),
        )
        session = _session(self._model(), offer, instructions)
        reply = await self._caller.call(ROUTE, {"sdp": offer.sdp, "session": session})
        return _call(reply)

    async def status(self) -> domain.Status:
        return domain.Status(
            is_signed_in=await asyncio.to_thread(self._exchange.is_signed_in),
            voices=VOICES,
            default_voice=DEFAULT_VOICE,
        )


def _session(model: str, offer: domain.Offer, instructions: str) -> dict[str, object]:
    voice = offer.voice if offer.voice in VOICES else DEFAULT_VOICE
    return {
        "model": model,
        "instructions": instructions,
        "audio": {"output": {"voice": voice}},
        "delegation": {"type": "client"},
        # The voice may ignore `instructions` on their own.
        "initial_items": [
            chatgpt_messages.message("developer", instructions),
            *chatgpt_messages.as_messages(offer.earlier),
        ],
    }


def _call(reply: chatgpt_exchange.Reply) -> domain.Call:
    if len(reply.body) > ROUTE.max_reply_bytes:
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
