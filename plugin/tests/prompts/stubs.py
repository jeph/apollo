from __future__ import annotations

from typing import Any

from apollo_plugin.prompts import domain, hermes_adapter

UNUSED: Any = object()

SYMBOLS = hermes_adapter.HermesPromptSymbols(
    resolve_gateway_clarify=lambda _id, _response: True,
    get_pending_clarify=lambda _id: None,
    clarify_skipped_sentinel="\x00skipped",
    resolve_gateway_approval=lambda *_args: 1,
    resolve_gateway_approval_card=lambda *_args: 1,
    ack_gateway_approval=lambda _session, _request: False,
    observe_gateway_settle=lambda _session, _request, _observer: True,
    approval_timeout_seconds=lambda: 300,
    ea_default_reason_text=lambda: "dangerous command",
    translate=str,
    resolve_slash_confirm=UNUSED,
    get_pending_slash_confirm=lambda _session: None,
    clear_slash_confirm=UNUSED,
    clear_if_stale_slash_confirm=lambda _session, **_options: False,
    slash_confirm_default_timeout=300,
    combined_selection_warning=lambda _model, **_options: None,
    get_provider_label=str,
    picker_row_suffix=lambda _row, _model: "",
)

PROMPTS = domain.PromptDependencies(
    clarify_resolver=UNUSED,
    approval_resolver=UNUSED,
    event_publisher=UNUSED,
    clock=UNUSED,
    id_factory=UNUSED,
    slash_confirm_resolver=UNUSED,
    model_selection_guard=UNUSED,
    reply_publisher=UNUSED,
    timer_scheduler=UNUSED,
)
