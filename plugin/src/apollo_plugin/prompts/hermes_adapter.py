from __future__ import annotations

import asyncio
import dataclasses
import importlib
from typing import TYPE_CHECKING, Any

from apollo_plugin.prompts import domain as prompts_domain

if TYPE_CHECKING:
    from collections.abc import Awaitable, Callable, Sequence

_CHOICE_DICT_KEYS = ("label", "description", "text", "title")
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
    resolve_gateway_approval: Callable[..., int]
    resolve_gateway_approval_card: Callable[..., int]
    ack_gateway_approval: Callable[[str, str], bool]
    observe_gateway_settle: Callable[[str, str, Callable[[str], None]], bool]
    approval_timeout_seconds: Callable[[], int]
    ea_default_reason_text: Callable[[], str]
    translate: Callable[..., str]
    resolve_slash_confirm: Callable[..., Awaitable[str | None]] | None = None
    get_pending_slash_confirm: Callable[[str], dict[str, object] | None] | None = None
    clear_slash_confirm: Callable[..., bool] | None = None
    clear_if_stale_slash_confirm: Callable[..., bool] | None = None
    slash_confirm_default_timeout: int = (
        prompts_domain.DEFAULT_SLASH_CONFIRM_TIMEOUT_SECONDS
    )
    combined_selection_warning: Callable[..., object | None] | None = None
    get_provider_label: Callable[[str], str] | None = None
    picker_row_suffix: Callable[[object, str], str] | None = None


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
    raw_timeout = getattr(
        slash_confirm_mod,
        "DEFAULT_TIMEOUT_SECONDS",
        prompts_domain.DEFAULT_SLASH_CONFIRM_TIMEOUT_SECONDS,
    )
    slash_timeout = (
        raw_timeout
        if isinstance(raw_timeout, int)
        and not isinstance(raw_timeout, bool)
        and raw_timeout > 0
        else prompts_domain.DEFAULT_SLASH_CONFIRM_TIMEOUT_SECONDS
    )
    return HermesPromptSymbols(
        resolve_gateway_clarify=clarify_mod.resolve_gateway_clarify,
        get_pending_clarify=clarify_mod.get_pending,
        clarify_skipped_sentinel=str(clarify_mod.SKIPPED),
        resolve_gateway_approval=gate_mod.resolve_gateway_approval,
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
        slash_confirm_default_timeout=slash_timeout,
        combined_selection_warning=guards_mod.combined_selection_warning,
        get_provider_label=providers_mod.get_label,
        picker_row_suffix=usage_mod.picker_row_suffix,
    )


def flatten_clarify_choices(
    raw_choices: Sequence[object] | None,
) -> tuple[str, ...]:
    if raw_choices is None or not raw_choices:
        return ()
    flattened: list[str] = []
    for item in raw_choices:
        text = _flatten_choice_item(item)
        if text:
            flattened.append(text)
    return tuple(flattened)


def _first_choice_dict_text(item: dict[object, object]) -> str:
    for key in _CHOICE_DICT_KEYS:
        value = item.get(key)
        if not isinstance(value, str):
            continue
        cleaned = value.strip()
        if cleaned:
            return cleaned
    return ""


def _flatten_choice_item(item: object) -> str:
    if item is None:
        return ""
    if isinstance(item, str):
        return item.strip()
    if isinstance(item, dict):
        return _first_choice_dict_text(item)
    if isinstance(item, (list, tuple)):
        parts = [_flatten_choice_item(part) for part in item]
        return " ".join(part for part in parts if part).strip()
    return str(item).strip()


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
        request_id: str | None,
    ) -> bool:
        symbols = self._get_symbols()
        if request_id is not None and request_id:
            resolved = symbols.resolve_gateway_approval_card(
                session_key,
                choice.value,
                request_id,
            )
            return resolved > 0
        resolved = symbols.resolve_gateway_approval(session_key, choice.value)
        return resolved > 0

    def is_approval_pending(self, session_key: str, request_id: str) -> bool:
        return bool(self._get_symbols().ack_gateway_approval(session_key, request_id))

    def is_clarify_multi_select(self, clarify_id: str) -> bool:
        pending = self._get_symbols().get_pending_clarify(clarify_id)
        return bool(getattr(pending, "multi_select", False))

    def clarify_skip_hints(self) -> tuple[str, ...]:
        translated = self._safe_translate(_I18N_KEY_SKIP_HINT)
        if translated is not None:
            return (translated,)
        return ()

    def generic_approval_reasons(self) -> tuple[str, ...]:
        try:
            default_reason = self._get_symbols().ea_default_reason_text()
        except (AttributeError, LookupError, RuntimeError, TypeError):
            return ()
        if isinstance(default_reason, str) and default_reason.strip():
            return (default_reason.strip(),)
        return ()

    def approval_timeout_seconds(self) -> int | None:
        try:
            timeout = self._get_symbols().approval_timeout_seconds()
        except (AttributeError, LookupError, RuntimeError, TypeError):
            return None
        if isinstance(timeout, int) and not isinstance(timeout, bool) and timeout > 0:
            return timeout
        return None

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
        cancelled_text = self._safe_translate(_I18N_KEY_CLARIFY_CANCELLED)
        if stripped == cancelled_text:
            return prompts_domain.PromptCloseReason.CANCELLED

        expired_text = self._safe_translate(_I18N_KEY_CLARIFY_EXPIRED)
        if stripped == expired_text:
            return prompts_domain.PromptCloseReason.TIMED_OUT

        answered_skip = self._safe_translate(
            _I18N_KEY_CLARIFY_ANSWERED, response="skip"
        )
        if (
            answered_skip is not None
            and stripped.casefold() == answered_skip.casefold()
        ):
            return prompts_domain.PromptCloseReason.SKIPPED

        answered_prefix = self._safe_translate(_I18N_KEY_CLARIFY_ANSWERED, response="")
        if answered_prefix is not None and stripped.startswith(answered_prefix):
            return prompts_domain.PromptCloseReason.ANSWERED

        return prompts_domain.PromptCloseReason.CANCELLED

    async def resolve_slash_confirm(
        self,
        session_key: str,
        confirm_id: str,
        choice: prompts_domain.SlashConfirmDecision,
    ) -> prompts_domain.SlashConfirmResolution:
        symbols = self._get_symbols()
        resolve_fn = symbols.resolve_slash_confirm
        if resolve_fn is None or not self.is_slash_confirm_pending(
            session_key, confirm_id
        ):
            return prompts_domain.SlashConfirmResolution(resolved=False)

        reply = await resolve_fn(session_key, confirm_id, choice.value)
        reply_text = reply if isinstance(reply, str) and reply.strip() else None
        return prompts_domain.SlashConfirmResolution(
            resolved=True,
            reply_text=reply_text,
        )

    def clear_slash_confirm(
        self,
        session_key: str,
        *,
        confirm_id: str | None = None,
    ) -> bool:
        clear_fn = self._get_symbols().clear_slash_confirm
        if clear_fn is None:
            return False
        return bool(clear_fn(session_key, confirm_id=confirm_id))

    def is_slash_confirm_pending(
        self,
        session_key: str,
        confirm_id: str,
    ) -> bool:
        symbols = self._get_symbols()
        clear_if_stale_fn = symbols.clear_if_stale_slash_confirm
        if clear_if_stale_fn is not None:
            clear_if_stale_fn(
                session_key, timeout=symbols.slash_confirm_default_timeout
            )
        get_pending_fn = symbols.get_pending_slash_confirm
        if get_pending_fn is None:
            return False
        pending = get_pending_fn(session_key)
        if not isinstance(pending, dict):
            return False
        return str(pending.get("confirm_id") or "") == confirm_id

    def slash_confirm_timeout_seconds(self) -> int:
        timeout = self._get_symbols().slash_confirm_default_timeout
        if isinstance(timeout, int) and not isinstance(timeout, bool) and timeout > 0:
            return timeout
        return prompts_domain.DEFAULT_SLASH_CONFIRM_TIMEOUT_SECONDS

    def slash_confirm_action_labels(self) -> tuple[str, str, str]:
        return (
            self._safe_translate(_I18N_KEY_SLASH_CONFIRM_ONCE)
            or prompts_domain.DEFAULT_SLASH_CONFIRM_APPROVE_ONCE_LABEL,
            self._safe_translate(_I18N_KEY_SLASH_CONFIRM_ALWAYS)
            or prompts_domain.DEFAULT_SLASH_CONFIRM_ALWAYS_APPROVE_LABEL,
            self._safe_translate(_I18N_KEY_SLASH_CONFIRM_CANCEL)
            or prompts_domain.DEFAULT_SLASH_CONFIRM_CANCEL_LABEL,
        )

    def model_warning_confirm_label(self) -> str:
        return (
            self._safe_translate(_I18N_KEY_PICKER_SWITCH_ANYWAY)
            or prompts_domain.DEFAULT_MODEL_WARNING_CONFIRM_LABEL
        )

    def cancel_label(self) -> str:
        return (
            self._safe_translate(_I18N_KEY_SLASH_CONFIRM_CANCEL)
            or prompts_domain.DEFAULT_SLASH_CONFIRM_CANCEL_LABEL
        )

    def provider_display_name(self, provider_slug: str) -> str | None:
        cleaned = provider_slug.strip()
        if not cleaned:
            return None
        get_label_fn = self._get_symbols().get_provider_label
        if get_label_fn is None:
            return cleaned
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
        suffix_fn = self._get_symbols().picker_row_suffix
        if suffix_fn is None:
            return None
        try:
            rendered = suffix_fn(provider_row, model_id)
        except (AttributeError, LookupError, RuntimeError, TypeError):
            return None
        if isinstance(rendered, str) and rendered.strip():
            return rendered.strip()
        return None

    def is_usage_limit_offer_title(self, raw_title: str) -> bool:
        title, _ = prompts_domain.split_choice_picker_title(raw_title)
        if not title:
            return False
        offer_title = self._safe_translate(_I18N_KEY_USAGE_LIMIT_TITLE)
        if offer_title is None:
            return False
        return title.casefold() == offer_title.casefold()

    async def check_model_selection(
        self,
        model_id: str,
        *,
        provider: str,
    ) -> prompts_domain.ModelSelectionWarning | None:
        guard_fn = self._get_symbols().combined_selection_warning
        if guard_fn is None:
            return None
        try:
            warning = await asyncio.to_thread(guard_fn, model_id, provider=provider)
        except (
            AttributeError,
            KeyError,
            LookupError,
            OSError,
            RuntimeError,
            TypeError,
        ):
            return None
        if warning is None:
            return None
        message = str(getattr(warning, "message", "") or "").strip()
        if not message:
            return None
        return prompts_domain.ModelSelectionWarning(
            kind=str(getattr(warning, "kind", "") or "warning"),
            title=str(
                getattr(warning, "title", "")
                or prompts_domain.DEFAULT_MODEL_GUARD_CONFIRM_TITLE,
            ),
            model=str(getattr(warning, "model", model_id) or model_id),
            provider=str(getattr(warning, "provider", provider) or provider),
            message=message,
        )

    def _safe_translate(self, key: str, **kwargs: object) -> str | None:
        try:
            rendered = self._get_symbols().translate(key, **kwargs)
        except (AttributeError, LookupError, RuntimeError, TypeError):
            return None
        if not isinstance(rendered, str):
            return None
        stripped = rendered.strip()
        if not stripped or stripped == key:
            return None
        return stripped
