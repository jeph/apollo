from __future__ import annotations

import functools
import time
from typing import TYPE_CHECKING, Any

from apollo_plugin.live import (
    chatgpt_calls,
    chatgpt_exchange,
    chatgpt_judge,
    chatgpt_looks,
    development_exchange,
    domain,
    fast_model,
    hermes_voice,
    locality,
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
    read_model = functools.partial(_model, get_setting)
    fast_model_name = functools.partial(
        read_model, fast_model.MODEL_SETTING, fast_model.DEFAULT_MODEL
    )
    build_fast_model = functools.partial(
        fast_model.FastModel, exchange, model=fast_model_name, now_ms=now_ms
    )
    return domain.LiveService(
        calls=chatgpt_calls.ChatGptCalls(
            exchange,
            model=functools.partial(
                read_model, chatgpt_calls.MODEL_SETTING, chatgpt_calls.DEFAULT_MODEL
            ),
            hermes=chatgpt_calls.HermesSettings(
                home_time_zone=locality.read_home_time_zone,
                voice_instructions=hermes_voice.read_instructions,
            ),
            now_ms=now_ms,
        ),
        screens=chatgpt_looks.ChatGptLooks(
            notes=build_fast_model(timeout_seconds=chatgpt_looks.NOTE_TIMEOUT_SECONDS),
            answers=build_fast_model(
                timeout_seconds=chatgpt_looks.ANSWER_TIMEOUT_SECONDS
            ),
        ),
        judge=chatgpt_judge.ChatGptJudge(
            build_fast_model(timeout_seconds=chatgpt_judge.JUDGE_TIMEOUT_SECONDS),
            monotonic_seconds=time.monotonic,
        ),
    )


def _model(get_setting: Callable[[str], object], setting: str, default: str) -> str:
    value = get_setting(setting)
    if isinstance(value, str) and (model := value.strip()):
        return model
    return default
