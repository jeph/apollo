from __future__ import annotations

import asyncio
import dataclasses
import importlib
from typing import TYPE_CHECKING, Any

from apollo_plugin.prompts import domain as prompts_domain

if TYPE_CHECKING:
    from collections.abc import Awaitable, Callable

_I18N_KEY_SKIP_HINT = "gateway.clarify.skip_hint"
_I18N_KEY_CLARIFY_CANCELLED = "gateway.clarify.cancelled"
_I18N_KEY_CLARIFY_EXPIRED = "gateway.clarify.expired"
_I18N_KEY_CLARIFY_ANSWERED = "gateway.clarify.answered"
_I18N_KEY_USAGE_LIMIT_TITLE = "gateway.usage_limit.picker_title"
_I18N_KEY_SLASH_CONFIRM_ONCE = "platform.discord.slash_confirm.approve_once"
_I18N_KEY_SLASH_CONFIRM_ALWAYS = "platform.discord.slash_confirm.always_approve"
_I18N_KEY_SLASH_CONFIRM_CANCEL = "platform.discord.slash_confirm.cancel"
_I18N_KEY_PICKER_SWITCH_ANYWAY = "platform.discord.picker.switch_anyway"
_APPROVAL_SETTLE_TIMEOUT = "timeout"
_APPROVAL_SETTLE_RESOLVED = "resolved"


@dataclasses.dataclass(frozen=True)
class HermesPromptSymbols:
    resolve_gateway_clarify: Callable[[str, str], bool]
    get_pending_clarify: Callable[[str], object | None]
    clarify_skipped_sentinel: str
    resolve_gateway_approval_card: Callable[..., int]
    ack_gateway_approval: Callable[[str, str], bool]
    observe_gateway_settle: Callable[[str, str, Callable[[str], None]], bool]
    approval_timeout_seconds: Callable[[], int]
    ea_default_reason_text: Callable[[], str]
    translate: Callable[..., str]
    resolve_slash_confirm: Callable[..., Awaitable[str | None]]
    get_pending_slash_confirm: Callable[[str], dict[str, object] | None]
    clear_slash_confirm: Callable[..., bool]
    clear_if_stale_slash_confirm: Callable[..., bool]
    slash_confirm_default_timeout: int
    combined_selection_warning: Callable[..., Any]
    get_provider_label: Callable[[str], str]
    picker_row_suffix: Callable[[object, str], str]


def _load_hermes_prompt_symbols() -> HermesPromptSymbols:
    clarify_mod: Any = importlib.import_module("approval.clarify_gateway")
    gate_mod: Any = importlib.import_module("approval.gate")
    slash_confirm_mod: Any = importlib.import_module("approval.slash_confirm")
    exec_approval_mod: Any = importlib.import_module(
        "gateway.platforms.base_exec_approval",
    )
    i18n_mod: Any = importlib.import_module("agent.i18n")
    guards_mod: Any = importlib.import_module("hermes_cli.model_selection_guards")
    providers_mod: Any = importlib.import_module("hermes_cli.providers")
    usage_mod: Any = importlib.import_module("hermes_cli.model_picker_usage")
    return HermesPromptSymbols(
        resolve_gateway_clarify=clarify_mod.resolve_gateway_clarify,
        get_pending_clarify=clarify_mod.get_pending,
        clarify_skipped_sentinel=str(clarify_mod.SKIPPED),
        resolve_gateway_approval_card=gate_mod.resolve_gateway_approval_card,
        ack_gateway_approval=gate_mod.ack_gateway_approval,
        observe_gateway_settle=gate_mod.observe_gateway_settle,
        approval_timeout_seconds=exec_approval_mod.approval_timeout_seconds,
        ea_default_reason_text=exec_approval_mod.ea_default_reason_text,
        translate=i18n_mod.t,
        resolve_slash_confirm=slash_confirm_mod.resolve,
        get_pending_slash_confirm=slash_confirm_mod.get_pending,
        clear_slash_confirm=slash_confirm_mod.clear,
        clear_if_stale_slash_confirm=slash_confirm_mod.clear_if_stale,
        slash_confirm_default_timeout=slash_confirm_mod.DEFAULT_TIMEOUT_SECONDS,
        combined_selection_warning=guards_mod.combined_selection_warning,
        get_provider_label=providers_mod.get_label,
        picker_row_suffix=usage_mod.picker_row_suffix,
    )


def map_approval_settle_reason(
    raw_reason: str,
) -> prompts_domain.PromptCloseReason:
    normalized = raw_reason.strip().casefold()
    if normalized == _APPROVAL_SETTLE_TIMEOUT:
        return prompts_domain.PromptCloseReason.TIMED_OUT
    if normalized == _APPROVAL_SETTLE_RESOLVED:
        return prompts_domain.PromptCloseReason.ANSWERED
    return prompts_domain.PromptCloseReason.CANCELLED


class HermesPromptBridge:
    def __init__(
        self,
        *,
        symbols: HermesPromptSymbols | None = None,
    ) -> None:
        self._symbols = symbols

    def _get_symbols(self) -> HermesPromptSymbols:
        if self._symbols is None:
            self._symbols = _load_hermes_prompt_symbols()
        return self._symbols

    def resolve_clarify(self, clarify_id: str, response: str) -> bool:
        return bool(self._get_symbols().resolve_gateway_clarify(clarify_id, response))

    def resolve_clarify_skip(self, clarify_id: str) -> bool:
        symbols = self._get_symbols()
        return bool(
            symbols.resolve_gateway_clarify(
                clarify_id,
                symbols.clarify_skipped_sentinel,
            ),
        )

    def resolve_approval(
        self,
        session_key: str,
        choice: prompts_domain.ApprovalDecision,
        *,
        request_id: str,
    ) -> bool:
        resolved = self._get_symbols().resolve_gateway_approval_card(
            session_key, choice.value, request_id
        )
        return resolved > 0

    def is_approval_pending(self, session_key: str, request_id: str) -> bool:
        return bool(self._get_symbols().ack_gateway_approval(session_key, request_id))

    def is_clarify_multi_select(self, clarify_id: str) -> bool:
        pending = self._get_symbols().get_pending_clarify(clarify_id)
        return bool(getattr(pending, "multi_select", False))

    def clarify_skip_hints(self) -> tuple[str, ...]:
        return (self._translate(_I18N_KEY_SKIP_HINT),)

    def generic_approval_reasons(self) -> tuple[str, ...]:
        return (self._get_symbols().ea_default_reason_text(),)

    def approval_timeout_seconds(self) -> int | None:
        timeout = self._get_symbols().approval_timeout_seconds()
        return timeout if timeout > 0 else None

    def observe_approval_settle(
        self,
        session_key: str,
        request_id: str,
        observer: Callable[[str], None],
    ) -> bool:
        return bool(
            self._get_symbols().observe_gateway_settle(
                session_key,
                request_id,
                observer,
            ),
        )

    def classify_clarify_retire_notice(
        self,
        notice: str,
        *,
        stop_requested: bool,
    ) -> prompts_domain.PromptCloseReason:
        if stop_requested:
            return prompts_domain.PromptCloseReason.CANCELLED

        stripped = notice.strip()
        cancelled_text = self._translate(_I18N_KEY_CLARIFY_CANCELLED)
        if stripped == cancelled_text:
            return prompts_domain.PromptCloseReason.CANCELLED

        expired_text = self._translate(_I18N_KEY_CLARIFY_EXPIRED)
        if stripped == expired_text:
            return prompts_domain.PromptCloseReason.TIMED_OUT

        answered_skip = self._translate(_I18N_KEY_CLARIFY_ANSWERED, response="skip")
        if stripped.casefold() == answered_skip.casefold():
            return prompts_domain.PromptCloseReason.SKIPPED

        answered_prefix = self._translate(_I18N_KEY_CLARIFY_ANSWERED, response="")
        if stripped.startswith(answered_prefix):
            return prompts_domain.PromptCloseReason.ANSWERED

        return prompts_domain.PromptCloseReason.CANCELLED

    async def resolve_slash_confirm(
        self,
        session_key: str,
        confirm_id: str,
        choice: prompts_domain.SlashConfirmDecision,
    ) -> prompts_domain.SlashConfirmResolution:
        if not self.is_slash_confirm_pending(session_key, confirm_id):
            return prompts_domain.SlashConfirmResolution(resolved=False)

        reply = await self._get_symbols().resolve_slash_confirm(
            session_key, confirm_id, choice.value
        )
        reply_text = reply if isinstance(reply, str) and reply.strip() else None
        return prompts_domain.SlashConfirmResolution(
            resolved=True,
            reply_text=reply_text,
        )

    def clear_slash_confirm(
        self,
        session_key: str,
        *,
        confirm_id: str,
    ) -> None:
        self._get_symbols().clear_slash_confirm(session_key, confirm_id=confirm_id)

    def is_slash_confirm_pending(
        self,
        session_key: str,
        confirm_id: str,
    ) -> bool:
        symbols = self._get_symbols()
        symbols.clear_if_stale_slash_confirm(
            session_key, timeout=symbols.slash_confirm_default_timeout
        )
        pending = symbols.get_pending_slash_confirm(session_key)
        if not isinstance(pending, dict):
            return False
        return str(pending.get("confirm_id") or "") == confirm_id

    def slash_confirm_timeout_seconds(self) -> int:
        return self._get_symbols().slash_confirm_default_timeout

    def slash_confirm_action_labels(self) -> tuple[str, str, str]:
        return (
            self._translate(_I18N_KEY_SLASH_CONFIRM_ONCE),
            self._translate(_I18N_KEY_SLASH_CONFIRM_ALWAYS),
            self._translate(_I18N_KEY_SLASH_CONFIRM_CANCEL),
        )

    def model_warning_confirm_label(self) -> str:
        return self._translate(_I18N_KEY_PICKER_SWITCH_ANYWAY)

    def cancel_label(self) -> str:
        return self._translate(_I18N_KEY_SLASH_CONFIRM_CANCEL)

    def provider_display_name(self, provider_slug: str) -> str | None:
        cleaned = provider_slug.strip()
        if not cleaned:
            return None
        get_label_fn = self._get_symbols().get_provider_label
        try:
            rendered = get_label_fn(cleaned)
        except (AttributeError, LookupError, RuntimeError, TypeError):
            return cleaned
        if isinstance(rendered, str) and rendered.strip():
            return rendered.strip()
        return cleaned

    def model_usage_badge(
        self,
        provider_row: object,
        model_id: str,
    ) -> str | None:
        return (
            self._get_symbols().picker_row_suffix(provider_row, model_id).strip()
            or None
        )

    def is_usage_limit_offer_title(self, raw_title: str) -> bool:
        title, _ = prompts_domain.split_choice_picker_title(raw_title)
        if not title:
            return False
        offer_title = self._translate(_I18N_KEY_USAGE_LIMIT_TITLE)
        return title.casefold() == offer_title.casefold()

    async def check_model_selection(
        self,
        model_id: str,
        *,
        provider: str,
    ) -> prompts_domain.ModelSelectionWarning | None:
        warning = await asyncio.to_thread(
            self._get_symbols().combined_selection_warning, model_id, provider=provider
        )
        if warning is None:
            return None
        return prompts_domain.ModelSelectionWarning(
            title=warning.title, message=warning.message
        )

    def _translate(self, key: str, **kwargs: object) -> str:
        return self._get_symbols().translate(key, **kwargs).strip()
