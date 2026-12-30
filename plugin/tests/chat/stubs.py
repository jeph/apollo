from __future__ import annotations

import pathlib
import types
from typing import TYPE_CHECKING, Any

from tests.chat import read_store
from tests.prompts import stubs as prompt_stubs

from apollo_plugin.chat import (
    conversations,
    domain,
    hermes_media,
    hermes_platform_adapter,
)
from apollo_plugin.prompts import domain as prompts_domain

if TYPE_CHECKING:
    import datetime as dt
    from collections.abc import Callable

UNUSED = prompt_stubs.UNUSED
_LISTENER: Any = types.SimpleNamespace(
    on_turn_started=lambda _id: None,
    on_turn_completed=lambda _id: None,
    on_call_saved=lambda _id: None,
)
_EMOJI_STORE: Any = types.SimpleNamespace(list_emojis=dict, delete=lambda _id: None)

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


def conversation_dependencies(
    *,
    store: conversations.ConversationStore,
    event_publisher: conversations.ConversationEventPublisher,
    clock: Callable[[], dt.datetime],
    scheduler: domain.DeltaFlushScheduler,
) -> conversations.ConversationDependencies:
    return conversations.ConversationDependencies(
        store=store,
        event_publisher=event_publisher,
        clock=clock,
        scheduler=scheduler,
        reads=read_store.MemoryReadStore(),
        emojis=conversations.ConversationEmojis(_EMOJI_STORE, UNUSED),
        is_turn_active=lambda _id: False,
        on_conversation_deleted=lambda _id: None,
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
    scheduler=UNUSED,
    suggest_emoji=lambda _id, _text: None,
    screens=UNUSED,
    android_control=UNUSED,
)
