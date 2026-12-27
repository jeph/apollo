from __future__ import annotations

import dataclasses
import json
import time
import urllib.parse
from typing import TYPE_CHECKING

from apollo_plugin import config as plugin_config
from apollo_plugin.live import (
    chatgpt_calls,
    chatgpt_exchange,
    development_exchange,
    earlier_chat,
    fast_model,
)
from apollo_plugin.live import domain as live_domain

from apollo_dev.voice_cases import domain, performance

if TYPE_CHECKING:
    from collections.abc import Iterable, Mapping

_CALLER = "apollo-dev"

LANGUAGE = "en-US"
TIME_ZONE = "Europe/Lisbon"


@dataclasses.dataclass(frozen=True)
class VoiceSetup:
    instructions: str | None = None
    model: str | None = None
    voice: str | None = None


def exchange_at(url: str) -> development_exchange.DevelopmentExchange:
    address = urllib.parse.urlsplit(url)
    return development_exchange.DevelopmentExchange(
        plugin_config.LiveDevAddress(address.hostname or "", address.port or 80),
        headers=chatgpt_exchange.identity_headers(_CALLER),
    )


def fast_model_at(url: str, *, timeout_seconds: float) -> fast_model.FastModel:
    return fast_model.FastModel(
        exchange_at(url),
        model=lambda: fast_model.DEFAULT_MODEL,
        now_ms=lambda: int(time.time() * 1000),
        timeout_seconds=timeout_seconds,
    )


class PluginStart:
    def __init__(self, url: str, setup: VoiceSetup) -> None:
        self._voice = setup.voice
        exchange: chatgpt_calls.CallExchange = exchange_at(url)
        if setup.instructions is not None:
            exchange = _OtherInstructions(exchange, setup.instructions)
        self._calls = chatgpt_calls.ChatGptCalls(
            exchange,
            model=lambda: setup.model or chatgpt_calls.DEFAULT_MODEL,
            hermes=chatgpt_calls.HermesSettings(
                home_time_zone=lambda: None, voice_instructions=lambda: None
            ),
            now_ms=lambda: int(time.time() * 1000),
        )

    async def start(
        self, offer_sdp: str, history: Iterable[domain.Written] = ()
    ) -> live_domain.Call:
        offer = live_domain.Offer(
            sdp=offer_sdp,
            language=LANGUAGE,
            voice=self._voice,
            time_zone=TIME_ZONE,
            earlier=earlier_chat.newest(
                (
                    earlier_chat.Line(earlier_chat.Writer(written.writer), written.text)
                    for written in history
                    for _ in range(written.count)
                ),
                is_complete=True,
            ),
        )
        try:
            return await self._calls.start(offer)
        except live_domain.LiveError as error:
            msg = f"the call was refused: {getattr(error, 'message', None) or error!r}"
            raise performance.CallFailedError(msg) from error


class _OtherInstructions:
    def __init__(self, exchange: chatgpt_calls.CallExchange, instructions: str) -> None:
        self._exchange = exchange
        self._instructions = instructions

    def is_signed_in(self) -> bool | None:
        return self._exchange.is_signed_in()

    def post(
        self, route: chatgpt_exchange.Route, request: Mapping[str, object]
    ) -> chatgpt_exchange.Reply:
        match request:
            case {"session": {"instructions": str(original)}}:
                changed = json.dumps(request).replace(
                    json.dumps(original), json.dumps(self._instructions)
                )
                return self._exchange.post(route, json.loads(changed))
            case _:
                msg = "the plugin sent no instructions to replace"
                raise performance.CallFailedError(msg)
