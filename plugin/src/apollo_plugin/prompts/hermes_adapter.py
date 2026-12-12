from __future__ import annotations

import dataclasses
import importlib
from typing import TYPE_CHECKING, Any

from apollo_plugin.prompts import domain as prompts_domain

if TYPE_CHECKING:
    from collections.abc import Callable, Sequence

_CHOICE_DICT_KEYS = ("label", "description", "text", "title")
_I18N_KEY_SKIP_HINT = "gateway.clarify.skip_hint"
_I18N_KEY_CLARIFY_CANCELLED = "gateway.clarify.cancelled"
_I18N_KEY_CLARIFY_EXPIRED = "gateway.clarify.expired"
_I18N_KEY_CLARIFY_ANSWERED = "gateway.clarify.answered"
_APPROVAL_SETTLE_TIMEOUT = "timeout"
_APPROVAL_SETTLE_RESOLVED = "resolved"


@dataclasses.dataclass(frozen=True)
class HermesPromptSymbols:
    resolve_gateway_clarify: Callable[[str, str], bool]
    get_pending_clarify: Callable[[str], object | None]
    clarify_skipped_sentinel: str
    resolve_gateway_approval: Callable[..., int]
    resolve_gateway_approval_card: Callable[..., int]
    observe_gateway_settle: Callable[[str, str, Callable[[str], None]], bool]
    approval_timeout_seconds: Callable[[], int]
    ea_default_reason_text: Callable[[], str]
    translate: Callable[..., str]


def _load_hermes_prompt_symbols() -> HermesPromptSymbols:
    clarify_mod: Any = importlib.import_module("approval.clarify_gateway")
    gate_mod: Any = importlib.import_module("approval.gate")
    exec_approval_mod: Any = importlib.import_module(
        "gateway.platforms.base_exec_approval",
    )
    i18n_mod: Any = importlib.import_module("agent.i18n")
    return HermesPromptSymbols(
        resolve_gateway_clarify=clarify_mod.resolve_gateway_clarify,
        get_pending_clarify=clarify_mod.get_pending,
        clarify_skipped_sentinel=str(clarify_mod.SKIPPED),
        resolve_gateway_approval=gate_mod.resolve_gateway_approval,
        resolve_gateway_approval_card=gate_mod.resolve_gateway_approval_card,
        observe_gateway_settle=gate_mod.observe_gateway_settle,
        approval_timeout_seconds=exec_approval_mod.approval_timeout_seconds,
        ea_default_reason_text=exec_approval_mod.ea_default_reason_text,
        translate=i18n_mod.t,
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
        except (AttributeError, KeyError, LookupError, RuntimeError, TypeError):
            return ()
        if isinstance(default_reason, str) and default_reason.strip():
            return (default_reason.strip(),)
        return ()

    def approval_timeout_seconds(self) -> int | None:
        try:
            timeout = self._get_symbols().approval_timeout_seconds()
        except (AttributeError, KeyError, LookupError, RuntimeError, TypeError):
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
        if cancelled_text is not None and stripped == cancelled_text:
            return prompts_domain.PromptCloseReason.CANCELLED

        expired_text = self._safe_translate(_I18N_KEY_CLARIFY_EXPIRED)
        if expired_text is not None and stripped == expired_text:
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

    def _safe_translate(self, key: str, **kwargs: object) -> str | None:
        try:
            rendered = self._get_symbols().translate(key, **kwargs)
        except (AttributeError, KeyError, LookupError, RuntimeError, TypeError):
            return None
        if not isinstance(rendered, str):
            return None
        stripped = rendered.strip()
        if not stripped or stripped == key:
            return None
        return stripped
