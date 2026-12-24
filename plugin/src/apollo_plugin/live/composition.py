from __future__ import annotations

import functools
from typing import TYPE_CHECKING, Any

from apollo_plugin.live import (
    chatgpt_calls,
    chatgpt_exchange,
    chatgpt_looks,
    development_exchange,
    domain,
    home_time_zone,
    signed_in_exchange,
)

if TYPE_CHECKING:
    from collections.abc import Callable

    from apollo_plugin import config as plugin_config


def build_service(
    *,
    dev_address: plugin_config.LiveDevAddress | None,
    request_signed_in: Callable[..., Any] | None,
    hermes_version: str,
    get_setting: Callable[[str], object],
    now_ms: Callable[[], int],
) -> domain.LiveService:
    headers = chatgpt_exchange.identity_headers(hermes_version)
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
        return domain.LiveService(calls=None)
    return domain.LiveService(
        calls=chatgpt_calls.ChatGptCalls(
            exchange,
            model=functools.partial(
                _model,
                get_setting,
                chatgpt_calls.MODEL_SETTING,
                chatgpt_calls.DEFAULT_MODEL,
            ),
            home_time_zone=home_time_zone.read_home_time_zone,
            now_ms=now_ms,
        ),
        screens=chatgpt_looks.ChatGptLooks(
            exchange,
            model=functools.partial(
                _model,
                get_setting,
                chatgpt_looks.MODEL_SETTING,
                chatgpt_looks.DEFAULT_MODEL,
            ),
            now_ms=now_ms,
        ),
    )


def _model(get_setting: Callable[[str], object], setting: str, default: str) -> str:
    value = get_setting(setting)
    if isinstance(value, str) and (model := value.strip()):
        return model
    return default
