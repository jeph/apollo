from __future__ import annotations

import types
from typing import TYPE_CHECKING

from apollo_plugin.prompts import domain as prompts_domain
from apollo_plugin.prompts import hermes_adapter as prompts_hermes

if TYPE_CHECKING:
    from collections.abc import Callable


_TRANSLATIONS: dict[str, str] = {
    "gateway.clarify.skip_hint": 'Reply "skip" to skip this question.',
    "gateway.clarify.cancelled": "↩️ Clarification cancelled.",
    "gateway.clarify.expired": "⌛ Question expired.",
    "gateway.clarify.answered": "✅ answered: {response}",
}


def _fake_translate(key: str, **kwargs: object) -> str:
    template = _TRANSLATIONS.get(key, key)
    return template.format(**kwargs) if kwargs else template


class TestHermesPromptHelpers:
    def test_should_flatten_string_dict_and_sequence_clarify_choices(self) -> None:
        flattened = prompts_hermes.flatten_clarify_choices(
            [
                " 7:30 PM (Recommended) ",
                {"label": "7:15 PM"},
                {"description": "7:45 PM"},
                ["8:00", "PM"],
                None,
                {"name": "ignored"},
            ],
        )

        assert flattened == ("7:30 PM (Recommended)", "7:15 PM", "7:45 PM", "8:00 PM")

    def test_should_map_approval_settle_reasons_to_prompt_close_reasons(self) -> None:
        assert (
            prompts_hermes.map_approval_settle_reason("timeout")
            is prompts_domain.PromptCloseReason.TIMED_OUT
        )
        assert (
            prompts_hermes.map_approval_settle_reason("resolved")
            is prompts_domain.PromptCloseReason.ANSWERED
        )
        assert (
            prompts_hermes.map_approval_settle_reason("interrupted")
            is prompts_domain.PromptCloseReason.CANCELLED
        )
        assert (
            prompts_hermes.map_approval_settle_reason("session_closed")
            is prompts_domain.PromptCloseReason.CANCELLED
        )


class TestHermesPromptBridge:
    def test_should_delegate_clarify_and_approval_resolutions_to_hermes_symbols(
        self,
    ) -> None:
        clarify_calls: list[tuple[str, str]] = []
        card_calls: list[tuple[str, str, str]] = []
        fallback_calls: list[tuple[str, str]] = []
        observers: list[tuple[str, str, Callable[[str], None]]] = []

        def _resolve_clarify(clarify_id: str, response: str) -> bool:
            clarify_calls.append((clarify_id, response))
            return True

        def _get_pending(clarify_id: str) -> object | None:
            if clarify_id == "c-multi":
                return types.SimpleNamespace(multi_select=True)
            return types.SimpleNamespace(multi_select=False)

        def _resolve_approval(session_key: str, choice: str) -> int:
            fallback_calls.append((session_key, choice))
            return 1

        def _resolve_approval_card(
            session_key: str,
            choice: str,
            request_id: str,
        ) -> int:
            card_calls.append((session_key, choice, request_id))
            return 1

        def _observe_settle(
            session_key: str,
            request_id: str,
            observer: Callable[[str], None],
        ) -> bool:
            observers.append((session_key, request_id, observer))
            return True

        bridge = prompts_hermes.HermesPromptBridge(
            symbols=prompts_hermes.HermesPromptSymbols(
                resolve_gateway_clarify=_resolve_clarify,
                get_pending_clarify=_get_pending,
                clarify_skipped_sentinel="\x00skipped",
                resolve_gateway_approval=_resolve_approval,
                resolve_gateway_approval_card=_resolve_approval_card,
                ack_gateway_approval=lambda _s, request: request == "req-1",
                observe_gateway_settle=_observe_settle,
                approval_timeout_seconds=lambda: 300,
                ea_default_reason_text=lambda: "dangerous command",
                translate=_fake_translate,
            ),
        )

        assert bridge.resolve_clarify("c-1", "7:30 PM") is True
        assert bridge.resolve_clarify_skip("c-2") is True
        assert clarify_calls == [("c-1", "7:30 PM"), ("c-2", "\x00skipped")]
        assert bridge.is_clarify_multi_select("c-multi") is True
        assert bridge.is_clarify_multi_select("c-single") is False
        assert bridge.clarify_skip_hints() == ('Reply "skip" to skip this question.',)
        assert bridge.generic_approval_reasons() == ("dangerous command",)
        assert bridge.approval_timeout_seconds() == 300

        assert (
            bridge.resolve_approval(
                "apollo:dm:conv-1",
                prompts_domain.ApprovalDecision.ONCE,
                request_id="req-1",
            )
            is True
        )
        assert (
            bridge.resolve_approval(
                "apollo:dm:conv-1",
                prompts_domain.ApprovalDecision.DENY,
                request_id=None,
            )
            is True
        )
        assert card_calls == [("apollo:dm:conv-1", "once", "req-1")]
        assert fallback_calls == [("apollo:dm:conv-1", "deny")]

        assert bridge.is_approval_pending("s", "req-1") is True
        assert bridge.is_approval_pending("s", "req-2") is False

        assert bridge.observe_approval_settle("s", "req-1", lambda _r: None) is True
        assert len(observers) == 1

    def test_should_classify_clarify_retire_notices_accurately(self) -> None:
        bridge = prompts_hermes.HermesPromptBridge(
            symbols=prompts_hermes.HermesPromptSymbols(
                resolve_gateway_clarify=lambda _id, _resp: True,
                get_pending_clarify=lambda _id: None,
                clarify_skipped_sentinel="\x00skipped",
                resolve_gateway_approval=lambda *_a, **_kw: 1,
                resolve_gateway_approval_card=lambda *_a, **_kw: 1,
                ack_gateway_approval=lambda _s, _r: False,
                observe_gateway_settle=lambda _s, _r, _o: True,
                approval_timeout_seconds=lambda: 300,
                ea_default_reason_text=lambda: "dangerous command",
                translate=_fake_translate,
            ),
        )

        assert (
            bridge.classify_clarify_retire_notice(
                "⌛ Question expired.",
                stop_requested=False,
            )
            is prompts_domain.PromptCloseReason.TIMED_OUT
        )
        assert (
            bridge.classify_clarify_retire_notice(
                "⌛ Question expired.",
                stop_requested=True,
            )
            is prompts_domain.PromptCloseReason.CANCELLED
        )
        assert (
            bridge.classify_clarify_retire_notice(
                "↩️ Clarification cancelled.",
                stop_requested=False,
            )
            is prompts_domain.PromptCloseReason.CANCELLED
        )
        assert (
            bridge.classify_clarify_retire_notice(
                "✅ answered: 7:30 PM",
                stop_requested=False,
            )
            is prompts_domain.PromptCloseReason.ANSWERED
        )
        assert (
            bridge.classify_clarify_retire_notice(
                "✅ answered: skip",
                stop_requested=False,
            )
            is prompts_domain.PromptCloseReason.SKIPPED
        )
