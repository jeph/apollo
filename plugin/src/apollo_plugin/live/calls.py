from __future__ import annotations

import functools
from typing import TYPE_CHECKING, Any

from apollo_plugin.live import (
    chatgpt_calls,
    development_exchange,
    signed_in_exchange,
)

if TYPE_CHECKING:
    from collections.abc import Callable

    from apollo_plugin import config as plugin_config


def build_calls(
    *,
    dev_address: plugin_config.LiveDevAddress | None,
    request_signed_in: Callable[..., Any] | None,
    hermes_version: str,
    get_setting: Callable[[str], object],
    now_ms: Callable[[], int],
) -> chatgpt_calls.ChatGptCalls | None:
    headers = chatgpt_calls.call_headers(hermes_version)
    exchange: chatgpt_calls.CallExchange
    if dev_address is not None:
        exchange = development_exchange.DevelopmentExchange(
            dev_address, headers=headers
        )
    elif request_signed_in is not None:
        exchange = signed_in_exchange.SignedInExchange(
            request_signed_in, headers=headers, now_ms=now_ms
        )
    else:
        return None
    return chatgpt_calls.ChatGptCalls(
        exchange,
        model=functools.partial(chatgpt_calls.read_model, get_setting),
        now_ms=now_ms,
    )
