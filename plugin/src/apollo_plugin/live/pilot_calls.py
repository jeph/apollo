from __future__ import annotations

import datetime as dt
import logging
import zoneinfo
from typing import TYPE_CHECKING

import pydantic

from apollo_plugin.live import (
    chatgpt_calls,
    chatgpt_exchange,
    domain,
    locality,
    pilot_devices,
    pilot_prompt,
)

if TYPE_CHECKING:
    from collections.abc import Callable

MODEL_SETTING = "pilot_model"

ROUTE = chatgpt_exchange.Route(
    path="/realtime/sd",
    timeout_seconds=20.0,
    # The answer repeats the session, and JSON makes the SDP longer.
    max_reply_bytes=4 * domain.MAX_SDP_LENGTH,
    headers={"Accept": "application/json"},
)

_LOGGER = logging.getLogger(__name__)


def _tool(name: str, description: str, /, **texts: str) -> dict[str, object]:
    # Skydive refuses the whole session for `enum`, `default` or limits in here.
    return {
        "type": "function",
        "name": name,
        "description": description,
        "parameters": {
            "type": "object",
            "properties": {
                parameter: {"type": "string", "description": text}
                for parameter, text in texts.items()
            },
            "required": list(texts),
        },
    }


def _tools(device: pilot_devices.Device) -> tuple[dict[str, object], ...]:
    return (
        _tool(
            "ask_hermes",
            "Hand a request to Hermes, the user's agent, who knows their chats, "
            "memory, files, accounts and the web. The answer comes later as a message "
            'that starts with "Hermes answered".',
            request="What the user wants, with every detail Hermes needs.",
        ),
        _tool(
            "open_app",
            f"Open an app on the {device.name}. Faster than looking for its icon.",
            name=f"Name as shown on the {device.name}.",
        ),
        _tool(
            "open_link",
            f"Open a link on the {device.name}. {device.opening_links}",
            link="https, http, geo, tel, sms, smsto or mailto.",
        ),
        _tool(
            "read_screen",
            f"{device.reading}, for what is hard to read in the picture.",
        ),
    )


class _Session(pydantic.BaseModel):
    id: str = pydantic.Field(pattern=chatgpt_calls.CALL_ID_PATTERN)


class _Transport(pydantic.BaseModel):
    sdp: str = pydantic.Field(pattern=r"^v=0", max_length=domain.MAX_SDP_LENGTH)


class _Answer(pydantic.BaseModel):
    session: _Session
    transport: _Transport


class PilotCalls:
    def __init__(
        self,
        caller: chatgpt_calls.Caller,
        *,
        model: Callable[[], str | None],
        home_time_zone: Callable[[], str | None],
        now_ms: Callable[[], int],
    ) -> None:
        self._caller = caller
        self._model = model
        self._home_time_zone = home_time_zone
        self._now_ms = now_ms

    async def start(self, offer: domain.PilotOffer) -> domain.Call:
        reply = await self._caller.call(
            ROUTE,
            {
                "session": _session(
                    self._model(),
                    pilot_devices.DEVICES[offer.platform],
                    self._context(offer),
                ),
                "transport": {"type": "webrtc", "dcid": 0, "sdp": offer.sdp},
            },
        )
        return _call(reply)

    def _context(self, offer: domain.PilotOffer) -> str:
        time_zone = locality.known_time_zone(offer.time_zone) or self._home_time_zone()
        instructions = pilot_prompt.context(
            offer,
            language=locality.known_language(offer.language),
            local_time=None if time_zone is None else self._local_time(time_zone),
        )
        return instructions + pilot_prompt.chat(offer.earlier)

    def _local_time(self, time_zone: str) -> dt.datetime:
        return dt.datetime.fromtimestamp(
            self._now_ms() / 1000, zoneinfo.ZoneInfo(time_zone)
        )


def _computer(device: pilot_devices.Device) -> dict[str, object]:
    return {
        # Nobody has tried yet whether Skydive takes another one.
        "platform": "windows",
        "reasoning_effort": "low",
        "timing": {
            "sleep_mode": "relative",
            "client_monotonic": True,
            "client_action_freshness": True,
        },
        "keyboard": {
            "keys": device.keys,
            "symbolic_hotkeys": [],
        },
        "drawing": {"supported": ["ink"]},
        "previews": [],
        "command_extensions": ["confirm", "hangup"],
    }


def _session(
    model: str | None, device: pilot_devices.Device, context: str
) -> dict[str, object]:
    session: dict[str, object] = {
        "type": "skydive",
        "context": context,
        "computer": _computer(device),
        "tools": _tools(device),
    }
    if model is not None:
        session["model"] = model
    return session


def _call(reply: chatgpt_exchange.Reply) -> domain.Call:
    if len(reply.body) > ROUTE.max_reply_bytes:
        _LOGGER.warning("Pilot answer is too large")
        raise domain.UnavailableError
    try:
        answer = _Answer.model_validate_json(reply.body)
    except pydantic.ValidationError:
        _LOGGER.warning("Pilot answer has no usable call ID or SDP")
        raise domain.UnavailableError from None
    return domain.Call(call_id=answer.session.id, answer_sdp=answer.transport.sdp)
