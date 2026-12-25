from __future__ import annotations

import pathlib
import types
from typing import Any

from tests.prompts import stubs as prompt_stubs

from apollo_plugin.chat import domain, hermes_media, hermes_platform_adapter
from apollo_plugin.prompts import domain as prompts_domain

UNUSED = prompt_stubs.UNUSED
_LISTENER: Any = types.SimpleNamespace(
    on_turn_started=lambda _id: None, on_turn_completed=lambda _id: None
)

CHAT = domain.ChatDependencies(
    dedup_store=UNUSED,
    dispatcher=UNUSED,
    event_publisher=UNUSED,
    messages=UNUSED,
    clock=UNUSED,
    flush_scheduler=UNUSED,
    turn_lifecycle_listener=_LISTENER,
    has_active_prompt=lambda _id: False,
    inbox=UNUSED,
    attachment_store=UNUSED,
    create_delta_filter=hermes_media.MediaDeltaFilter,
)

RUNTIME = hermes_platform_adapter.PlatformAdapterRuntime(
    session=UNUSED,
    chat_service=UNUSED,
    stop_anchor_id_factory=lambda: "stop-1",
    turn_hook_bridge=UNUSED,
    private_dir=pathlib.Path(),
    inbox=UNUSED,
    prompt_service=prompts_domain.PromptService(prompt_stubs.PROMPTS),
    prompt_bridge=UNUSED,
    on_connected=lambda _loop: None,
    on_disconnected=lambda: None,
    close_resources=lambda: None,
    suggest_emoji=lambda _id, _text: None,
    screens=UNUSED,
    phone=UNUSED,
)
