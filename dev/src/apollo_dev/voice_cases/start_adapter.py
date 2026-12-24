from __future__ import annotations

import dataclasses
import functools
import json
import time
import urllib.parse
from typing import TYPE_CHECKING

from apollo_plugin import config as plugin_config
from apollo_plugin.live import chatgpt_calls, development_exchange
from apollo_plugin.live import domain as live_domain

from apollo_dev.voice_cases import performance

if TYPE_CHECKING:
    from collections.abc import Mapping

_CALLER = "apollo-dev"


@dataclasses.dataclass(frozen=True)
class VoiceSetup:
    instructions: str | None = None
    model: str | None = None
    voice: str | None = None


class PluginStart:
    def __init__(self, url: str, setup: VoiceSetup) -> None:
        address = urllib.parse.urlsplit(url)
        self._voice = setup.voice
        exchange: chatgpt_calls.CallExchange = development_exchange.DevelopmentExchange(
            plugin_config.LiveDevAddress(address.hostname or "", address.port or 80),
            headers=chatgpt_calls.call_headers(_CALLER),
        )
        if setup.instructions is not None:
            exchange = _OtherInstructions(exchange, setup.instructions)
        settings = {chatgpt_calls.MODEL_SETTING: setup.model}
        self._calls = chatgpt_calls.ChatGptCalls(
            exchange,
            model=functools.partial(chatgpt_calls.read_model, settings.get),
            now_ms=lambda: int(time.time() * 1000),
        )

    async def start(self, offer_sdp: str) -> live_domain.Call:
        offer = live_domain.Offer("voice-cases", offer_sdp, self._voice)
        try:
            return await self._calls.start(offer)
        except live_domain.LiveError as error:
            msg = f"the call was refused: {getattr(error, 'message', None) or error!r}"
            raise performance.CallFailedError(msg) from error


class _OtherInstructions:
    def __init__(self, exchange: chatgpt_calls.CallExchange, instructions: str) -> None:
        self._exchange = exchange
        self._instructions = instructions

    def post(self, request: Mapping[str, object]) -> chatgpt_calls.Reply:
        match request:
            case {"session": {"instructions": str(original)}}:
                changed = json.dumps(request).replace(
                    json.dumps(original), json.dumps(self._instructions)
                )
                return self._exchange.post(json.loads(changed))
            case _:
                msg = "the plugin sent no instructions to replace"
                raise performance.CallFailedError(msg)
