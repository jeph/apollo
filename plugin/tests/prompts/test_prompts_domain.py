from __future__ import annotations

import asyncio
import datetime as dt
import json

import pytest

from apollo_plugin.chat import domain as chat_domain
from apollo_plugin.prompts import domain as prompts_domain

_FIXED_TIME = dt.datetime(2026, 12, 12, 6, 0, tzinfo=dt.UTC)
_FIXED_TIME_MS = chat_domain.datetime_to_epoch_ms(_FIXED_TIME)


class _RecordingClarifyResolver:
    def __init__(self, *, succeed: bool = True) -> None:
        self.succeed = succeed
        self.resolved_answers: list[tuple[str, str]] = []
        self.skipped_ids: list[str] = []

    def resolve_clarify(self, clarify_id: str, response: str) -> bool:
        self.resolved_answers.append((clarify_id, response))
        return self.succeed

    def resolve_clarify_skip(self, clarify_id: str) -> bool:
        self.skipped_ids.append(clarify_id)
        return self.succeed


class _RecordingApprovalResolver:
    def __init__(self, *, succeed: bool = True) -> None:
        self.succeed = succeed
        self.pending: set[str] = set()
        self.decisions: list[
            tuple[str, prompts_domain.ApprovalDecision, str | None]
        ] = []

    def is_approval_pending(self, session_key: str, request_id: str) -> bool:
        del session_key
        return request_id in self.pending

    def resolve_approval(
        self,
        session_key: str,
        choice: prompts_domain.ApprovalDecision,
        *,
        request_id: str | None,
    ) -> bool:
        self.decisions.append((session_key, choice, request_id))
        return self.succeed


class _RecordingPromptPublisher:
    def __init__(self) -> None:
        self.opened: list[prompts_domain.ActivePrompt] = []
        self.closed: list[prompts_domain.PromptClosedEvent] = []

    async def publish_prompt(self, prompt: prompts_domain.ActivePrompt) -> None:
        self.opened.append(prompt)

    async def publish_prompt_closed(
        self,
        event: prompts_domain.PromptClosedEvent,
    ) -> None:
        self.closed.append(event)


def _make_service(
    *,
    clarify_succeed: bool = True,
    approval_succeed: bool = True,
) -> tuple[
    prompts_domain.PromptService,
    _RecordingClarifyResolver,
    _RecordingApprovalResolver,
    _RecordingPromptPublisher,
]:
    clarify = _RecordingClarifyResolver(succeed=clarify_succeed)
    approval = _RecordingApprovalResolver(succeed=approval_succeed)
    publisher = _RecordingPromptPublisher()
    counter = 0

    def _next_id() -> str:
        nonlocal counter
        counter += 1
        return f"gen-{counter}"

    service = prompts_domain.PromptService(
        prompts_domain.PromptDependencies(
            clarify_resolver=clarify,
            approval_resolver=approval,
            event_publisher=publisher,
            clock=lambda: _FIXED_TIME,
            id_factory=_next_id,
        ),
    )
    return service, clarify, approval, publisher


class TestClarifyNormalization:
    def test_should_strip_default_skip_hint_and_preserve_multiline_question(
        self,
    ) -> None:
        raw = (
            "The clinic has three openings next.\n"
            "Which one should I ask for?\n"
            'Reply "skip" to skip this question.'
        )

        cleaned = prompts_domain.strip_clarify_skip_hint(raw)

        assert (
            cleaned
            == "The clinic has three openings next.\nWhich one should I ask for?"
        )

    def test_should_strip_localized_extra_skip_hint_case_insensitively(self) -> None:
        raw = '¿Qué hora prefieres?\n\n  responde "omitir" para omitir.  '

        cleaned = prompts_domain.strip_clarify_skip_hint(
            raw,
            extra_skip_hints=('Responde "omitir" para omitir.',),
        )

        assert cleaned == "¿Qué hora prefieres?"

    def test_should_extract_recommended_flag_and_strip_suffix(self) -> None:
        choices = prompts_domain.parse_clarify_choices(
            [
                "7:30 PM (Recommended)",
                "7:15 PM",
                "  7:45 PM  ",
                "",
            ],
        )

        assert choices == (
            prompts_domain.PromptChoice(label="7:30 PM", recommended=True),
            prompts_domain.PromptChoice(label="7:15 PM", recommended=False),
            prompts_domain.PromptChoice(label="7:45 PM", recommended=False),
        )

    def test_should_not_produce_empty_label_when_choice_is_only_recommended_suffix(
        self,
    ) -> None:
        choices = prompts_domain.parse_clarify_choices(["(Recommended)"])

        assert choices == (
            prompts_domain.PromptChoice(label="(Recommended)", recommended=False),
        )

    def test_should_preserve_long_and_unicode_choices(self) -> None:
        long_choice = (
            "Friday 12 December at 9:15 AM with Dr. Okafor 🩺 — "
            "before your stand-up (Recommended)"
        )

        choices = prompts_domain.parse_clarify_choices([long_choice, "Monday 🗓️"])

        assert choices == (
            prompts_domain.PromptChoice(
                label=(
                    "Friday 12 December at 9:15 AM with Dr. Okafor 🩺 — "
                    "before your stand-up"
                ),
                recommended=True,
            ),
            prompts_domain.PromptChoice(label="Monday 🗓️", recommended=False),
        )


class TestApprovalNormalization:
    def test_should_omit_generic_dangerous_command_reason(self) -> None:
        assert prompts_domain.normalize_approval_reason("dangerous command") is None
        assert prompts_domain.normalize_approval_reason("  Dangerous Command  ") is None
        assert prompts_domain.normalize_approval_reason("   ") is None
        assert prompts_domain.normalize_approval_reason(None) is None

    def test_should_omit_localized_generic_reason_and_keep_specific_reason(
        self,
    ) -> None:
        assert (
            prompts_domain.normalize_approval_reason(
                "comando peligroso",
                generic_reasons=("comando peligroso",),
            )
            is None
        )
        assert (
            prompts_domain.normalize_approval_reason(
                "  recursive delete  ",
                generic_reasons=("dangerous command",),
            )
            == "recursive delete"
        )

    def test_should_parse_approval_actions_preserving_order_and_styles(self) -> None:
        actions = prompts_domain.parse_approval_actions(
            [
                prompts_domain.RawApprovalAction("Allow Once", "once", "primary"),
                prompts_domain.RawApprovalAction("Allow Session", "session", ""),
                prompts_domain.RawApprovalAction("Always Allow", "always", ""),
                prompts_domain.RawApprovalAction("Deny", "deny", "danger"),
            ],
        )

        assert actions == (
            prompts_domain.ApprovalAction(
                label="Allow Once",
                choice=prompts_domain.ApprovalDecision.ONCE,
                style=prompts_domain.PromptActionStyle.PRIMARY,
            ),
            prompts_domain.ApprovalAction(
                label="Allow Session",
                choice=prompts_domain.ApprovalDecision.SESSION,
                style=prompts_domain.PromptActionStyle.SECONDARY,
            ),
            prompts_domain.ApprovalAction(
                label="Always Allow",
                choice=prompts_domain.ApprovalDecision.ALWAYS,
                style=prompts_domain.PromptActionStyle.SECONDARY,
            ),
            prompts_domain.ApprovalAction(
                label="Deny",
                choice=prompts_domain.ApprovalDecision.DENY,
                style=prompts_domain.PromptActionStyle.DANGER,
            ),
        )


class TestPromptServiceQuestions:
    def test_should_open_and_resolve_single_select_question_by_choice(self) -> None:
        async def _scenario() -> None:
            service, clarify, _, publisher = _make_service()

            opened = await service.open_question(
                prompts_domain.OpenQuestionInput(
                    clarify_id="abc123",
                    conversation_id="conv-1",
                    session_key="apollo:dm:conv-1",
                    raw_question=(
                        'Which time should I book?\nReply "skip" to skip this question.'
                    ),
                    raw_choices=["7:30 PM (Recommended)", "7:15 PM", "7:45 PM"],
                    multi_select=False,
                ),
            )

            expected_prompt = prompts_domain.ActivePrompt(
                prompt_id="clarify:abc123",
                conversation_id="conv-1",
                kind=prompts_domain.PromptKind.QUESTION,
                timestamp_ms=_FIXED_TIME_MS,
                question=prompts_domain.QuestionPrompt(
                    question="Which time should I book?",
                    choices=(
                        prompts_domain.PromptChoice(label="7:30 PM", recommended=True),
                        prompts_domain.PromptChoice(label="7:15 PM", recommended=False),
                        prompts_domain.PromptChoice(label="7:45 PM", recommended=False),
                    ),
                    multi_select=False,
                    allow_free_text=True,
                    allow_skip=True,
                ),
            )
            assert opened == expected_prompt
            assert publisher.opened == [expected_prompt]
            assert service.list_active_prompts() == (expected_prompt,)

            result = await service.respond(
                prompts_domain.RespondPromptRequest(
                    prompt_id="clarify:abc123",
                    conversation_id="conv-1",
                    choice="7:30 PM",
                ),
            )

            assert result == prompts_domain.RespondPromptResult(
                prompt_id="clarify:abc123",
                conversation_id="conv-1",
                accepted=True,
                reason=prompts_domain.PromptCloseReason.ANSWERED,
            )
            assert clarify.resolved_answers == [("abc123", "7:30 PM")]
            assert service.list_active_prompts() == ()
            assert publisher.closed == [
                prompts_domain.PromptClosedEvent(
                    prompt_id="clarify:abc123",
                    conversation_id="conv-1",
                    kind=prompts_domain.PromptKind.QUESTION,
                    reason=prompts_domain.PromptCloseReason.ANSWERED,
                    timestamp_ms=_FIXED_TIME_MS,
                ),
            ]

        asyncio.run(_scenario())

    def test_should_resolve_multi_select_question_as_deduplicated_json_list(
        self,
    ) -> None:
        async def _scenario() -> None:
            service, clarify, _, publisher = _make_service()

            await service.open_question(
                prompts_domain.OpenQuestionInput(
                    clarify_id="multi1",
                    conversation_id="conv-2",
                    session_key="apollo:dm:conv-2",
                    raw_question="What should the digest include?",
                    raw_choices=[
                        "Calendar 📅 (Recommended)",
                        "Weather 🌤️",
                        "Deliveries",
                    ],
                    multi_select=True,
                ),
            )

            result = await service.respond(
                prompts_domain.RespondPromptRequest(
                    prompt_id="clarify:multi1",
                    conversation_id="conv-2",
                    choices=("Calendar 📅", "Weather 🌤️", "calendar 📅"),
                ),
            )

            assert result.reason is prompts_domain.PromptCloseReason.ANSWERED
            assert clarify.resolved_answers == [
                (
                    "multi1",
                    json.dumps(["Calendar 📅", "Weather 🌤️"], ensure_ascii=False),
                ),
            ]
            assert (
                publisher.closed[-1].reason is prompts_domain.PromptCloseReason.ANSWERED
            )

        asyncio.run(_scenario())

    def test_should_wrap_multi_select_free_text_in_json_array(self) -> None:
        async def _scenario() -> None:
            service, clarify, _, _ = _make_service()

            await service.open_question(
                prompts_domain.OpenQuestionInput(
                    clarify_id="multi2",
                    conversation_id="conv-2",
                    session_key="apollo:dm:conv-2",
                    raw_question="Pick topics",
                    raw_choices=["News", "Weather"],
                    multi_select=True,
                ),
            )

            await service.respond(
                prompts_domain.RespondPromptRequest(
                    prompt_id="clarify:multi2",
                    conversation_id="conv-2",
                    text="[custom] sports only",
                ),
            )

            assert clarify.resolved_answers == [
                ("multi2", json.dumps(["[custom] sports only"], ensure_ascii=False)),
            ]

        asyncio.run(_scenario())

    def test_should_distinguish_skip_button_from_literal_skip_free_text(self) -> None:
        async def _scenario() -> None:
            service, clarify, _, publisher = _make_service()

            await service.open_question(
                prompts_domain.OpenQuestionInput(
                    clarify_id="q-skip",
                    conversation_id="conv-1",
                    session_key="apollo:dm:conv-1",
                    raw_question="Anything else?",
                    raw_choices=None,
                ),
            )
            skip_result = await service.respond(
                prompts_domain.RespondPromptRequest(
                    prompt_id="clarify:q-skip",
                    conversation_id="conv-1",
                    skip=True,
                ),
            )

            assert skip_result.reason is prompts_domain.PromptCloseReason.SKIPPED
            assert clarify.skipped_ids == ["q-skip"]
            assert clarify.resolved_answers == []
            assert (
                publisher.closed[-1].reason is prompts_domain.PromptCloseReason.SKIPPED
            )

            await service.open_question(
                prompts_domain.OpenQuestionInput(
                    clarify_id="q-literal",
                    conversation_id="conv-1",
                    session_key="apollo:dm:conv-1",
                    raw_question="What word should I search for?",
                    raw_choices=None,
                ),
            )
            literal_result = await service.respond(
                prompts_domain.RespondPromptRequest(
                    prompt_id="clarify:q-literal",
                    conversation_id="conv-1",
                    text="skip",
                ),
            )

            assert literal_result.reason is prompts_domain.PromptCloseReason.ANSWERED
            assert clarify.resolved_answers == [("q-literal", "skip")]

        asyncio.run(_scenario())

    def test_should_reject_invalid_question_responses_without_closing_prompt(
        self,
    ) -> None:
        async def _scenario() -> None:
            service, clarify, _, publisher = _make_service()

            await service.open_question(
                prompts_domain.OpenQuestionInput(
                    clarify_id="q-val",
                    conversation_id="conv-1",
                    session_key="apollo:dm:conv-1",
                    raw_question="Pick one",
                    raw_choices=["A (Recommended)", "B"],
                    multi_select=False,
                ),
            )

            invalid_requests = [
                prompts_domain.RespondPromptRequest(
                    prompt_id="clarify:q-val",
                    conversation_id="conv-1",
                ),
                prompts_domain.RespondPromptRequest(
                    prompt_id="clarify:q-val",
                    conversation_id="conv-1",
                    choice="A",
                    skip=True,
                ),
                prompts_domain.RespondPromptRequest(
                    prompt_id="clarify:q-val",
                    conversation_id="conv-1",
                    cancel=True,
                ),
                prompts_domain.RespondPromptRequest(
                    prompt_id="clarify:q-val",
                    conversation_id="conv-1",
                    choice="Unknown",
                ),
                prompts_domain.RespondPromptRequest(
                    prompt_id="clarify:q-val",
                    conversation_id="conv-1",
                    choices=("A",),
                ),
                prompts_domain.RespondPromptRequest(
                    prompt_id="clarify:q-val",
                    conversation_id="conv-1",
                    text="   ",
                ),
                prompts_domain.RespondPromptRequest(
                    prompt_id="clarify:q-val",
                    conversation_id="conv-other",
                    choice="A",
                ),
            ]
            for bad_request in invalid_requests:
                with pytest.raises(prompts_domain.InvalidPromptParamsError):
                    await service.respond(bad_request)

            assert len(service.list_active_prompts()) == 1
            assert clarify.resolved_answers == []
            assert publisher.closed == []

        asyncio.run(_scenario())

    def test_should_enforce_first_answer_wins_and_conflict_on_expired_hermes_waiter(
        self,
    ) -> None:
        async def _scenario() -> None:
            service, _, _, publisher = _make_service(clarify_succeed=False)

            await service.open_question(
                prompts_domain.OpenQuestionInput(
                    clarify_id="q-stale",
                    conversation_id="conv-1",
                    session_key="apollo:dm:conv-1",
                    raw_question="Still there?",
                    raw_choices=["Yes", "No"],
                ),
            )

            with pytest.raises(prompts_domain.PromptConflictError):
                await service.respond(
                    prompts_domain.RespondPromptRequest(
                        prompt_id="clarify:q-stale",
                        conversation_id="conv-1",
                        choice="Yes",
                    ),
                )

            assert service.list_active_prompts() == ()
            assert (
                publisher.closed[-1].reason
                is prompts_domain.PromptCloseReason.TIMED_OUT
            )

            with pytest.raises(prompts_domain.PromptNotFoundError):
                await service.respond(
                    prompts_domain.RespondPromptRequest(
                        prompt_id="clarify:q-stale",
                        conversation_id="conv-1",
                        choice="Yes",
                    ),
                )

        asyncio.run(_scenario())


class TestPromptServiceApprovals:
    def test_should_open_and_resolve_exec_approval_preserving_buttons_and_reason(
        self,
    ) -> None:
        async def _scenario() -> None:
            service, _, approval, publisher = _make_service()

            opened = await service.open_approval(
                prompts_domain.OpenApprovalInput(
                    conversation_id="conv-nas",
                    session_key="apollo:dm:conv-nas",
                    request_id="req-99",
                    command="rm -rf /volume1/backups/2025-11-*",
                    raw_reason="recursive delete",
                    raw_actions=(
                        prompts_domain.RawApprovalAction(
                            "Allow Once",
                            "once",
                            "primary",
                        ),
                        prompts_domain.RawApprovalAction(
                            "Allow Session",
                            "session",
                            "",
                        ),
                        prompts_domain.RawApprovalAction(
                            "Always Allow",
                            "always",
                            "",
                        ),
                        prompts_domain.RawApprovalAction("Deny", "deny", "danger"),
                    ),
                    timeout_seconds=300,
                ),
            )

            assert opened == prompts_domain.ActivePrompt(
                prompt_id="approval:req-99",
                conversation_id="conv-nas",
                kind=prompts_domain.PromptKind.APPROVAL,
                timestamp_ms=_FIXED_TIME_MS,
                approval=prompts_domain.ApprovalPrompt(
                    command="rm -rf /volume1/backups/2025-11-*",
                    reason="recursive delete",
                    actions=(
                        prompts_domain.ApprovalAction(
                            label="Allow Once",
                            choice=prompts_domain.ApprovalDecision.ONCE,
                            style=prompts_domain.PromptActionStyle.PRIMARY,
                        ),
                        prompts_domain.ApprovalAction(
                            label="Allow Session",
                            choice=prompts_domain.ApprovalDecision.SESSION,
                            style=prompts_domain.PromptActionStyle.SECONDARY,
                        ),
                        prompts_domain.ApprovalAction(
                            label="Always Allow",
                            choice=prompts_domain.ApprovalDecision.ALWAYS,
                            style=prompts_domain.PromptActionStyle.SECONDARY,
                        ),
                        prompts_domain.ApprovalAction(
                            label="Deny",
                            choice=prompts_domain.ApprovalDecision.DENY,
                            style=prompts_domain.PromptActionStyle.DANGER,
                        ),
                    ),
                    smart_denied=False,
                    timeout_seconds=300,
                ),
            )

            result = await service.respond(
                prompts_domain.RespondPromptRequest(
                    prompt_id="approval:req-99",
                    conversation_id="conv-nas",
                    choice="once",
                ),
            )

            assert result == prompts_domain.RespondPromptResult(
                prompt_id="approval:req-99",
                conversation_id="conv-nas",
                accepted=True,
                reason=prompts_domain.PromptCloseReason.ANSWERED,
            )
            assert approval.decisions == [
                (
                    "apollo:dm:conv-nas",
                    prompts_domain.ApprovalDecision.ONCE,
                    "req-99",
                ),
            ]
            assert publisher.closed == [
                prompts_domain.PromptClosedEvent(
                    prompt_id="approval:req-99",
                    conversation_id="conv-nas",
                    kind=prompts_domain.PromptKind.APPROVAL,
                    reason=prompts_domain.PromptCloseReason.ANSWERED,
                    timestamp_ms=_FIXED_TIME_MS,
                ),
            ]

        asyncio.run(_scenario())

    def test_should_omit_generic_reason_and_reject_unoffered_approval_choice(
        self,
    ) -> None:
        async def _scenario() -> None:
            service, _, approval, _ = _make_service()

            opened = await service.open_approval(
                prompts_domain.OpenApprovalInput(
                    conversation_id="conv-nas",
                    session_key="apollo:dm:conv-nas",
                    request_id="req-deny-only",
                    command="find /volume1/backups -delete",
                    raw_reason="dangerous command",
                    raw_actions=(
                        prompts_domain.RawApprovalAction("Deny", "deny", "danger"),
                    ),
                ),
            )

            assert opened.approval is not None
            assert opened.approval.reason is None

            with pytest.raises(prompts_domain.InvalidPromptParamsError):
                await service.respond(
                    prompts_domain.RespondPromptRequest(
                        prompt_id="approval:req-deny-only",
                        conversation_id="conv-nas",
                        choice="once",
                    ),
                )

            with pytest.raises(prompts_domain.InvalidPromptParamsError):
                await service.respond(
                    prompts_domain.RespondPromptRequest(
                        prompt_id="approval:req-deny-only",
                        conversation_id="conv-nas",
                        skip=True,
                    ),
                )

            assert approval.decisions == []

            result = await service.respond(
                prompts_domain.RespondPromptRequest(
                    prompt_id="approval:req-deny-only",
                    conversation_id="conv-nas",
                    choice="deny",
                ),
            )
            assert result.accepted is True
            assert approval.decisions == [
                (
                    "apollo:dm:conv-nas",
                    prompts_domain.ApprovalDecision.DENY,
                    "req-deny-only",
                ),
            ]

        asyncio.run(_scenario())

    def test_should_close_prompt_idempotently_by_hermes_id_and_by_conversation(
        self,
    ) -> None:
        async def _scenario() -> None:
            service, _, _, publisher = _make_service()

            await service.open_approval(
                prompts_domain.OpenApprovalInput(
                    conversation_id="conv-1",
                    session_key="apollo:dm:conv-1",
                    request_id="req-1",
                    command="rm -rf /tmp/a",
                    raw_actions=(
                        prompts_domain.RawApprovalAction("Deny", "deny", "danger"),
                    ),
                ),
            )
            await service.open_question(
                prompts_domain.OpenQuestionInput(
                    clarify_id="c-1",
                    conversation_id="conv-1",
                    session_key="apollo:dm:conv-1",
                    raw_question="Confirm?",
                ),
            )

            closed_first = await service.close_prompt_by_hermes_id(
                kind=prompts_domain.PromptKind.APPROVAL,
                hermes_id="req-1",
                reason=prompts_domain.PromptCloseReason.TIMED_OUT,
            )
            closed_second = await service.close_prompt_by_hermes_id(
                kind=prompts_domain.PromptKind.APPROVAL,
                hermes_id="req-1",
                reason=prompts_domain.PromptCloseReason.TIMED_OUT,
            )
            closed_remaining = await service.close_prompts_for_conversation(
                "conv-1",
                reason=prompts_domain.PromptCloseReason.CANCELLED,
            )

            assert closed_first is True
            assert closed_second is False
            assert closed_remaining == 1
            assert [event.prompt_id for event in publisher.closed] == [
                "approval:req-1",
                "clarify:c-1",
            ]
            assert [event.reason for event in publisher.closed] == [
                prompts_domain.PromptCloseReason.TIMED_OUT,
                prompts_domain.PromptCloseReason.CANCELLED,
            ]

        asyncio.run(_scenario())

    def test_should_keep_only_approvals_hermes_still_waits_for_after_a_turn(
        self,
    ) -> None:
        async def _scenario() -> None:
            service, _, approval, publisher = _make_service()
            for request_id in ("turn", "helper-1", "helper-2"):
                await service.open_approval(
                    prompts_domain.OpenApprovalInput(
                        conversation_id="conv-1",
                        session_key="apollo:dm:conv-1",
                        request_id=request_id,
                        command=f"rm -rf /tmp/{request_id}",
                        raw_actions=(
                            prompts_domain.RawApprovalAction("Deny", "deny", "danger"),
                        ),
                    ),
                )
            await service.open_question(
                prompts_domain.OpenQuestionInput(
                    clarify_id="c-1",
                    conversation_id="conv-1",
                    session_key="apollo:dm:conv-1",
                    raw_question="Confirm?",
                ),
            )
            approval.pending = {"helper-1", "helper-2"}

            await service.on_conversation_turn_completed("conv-1")

            assert [event.prompt_id for event in publisher.closed] == [
                "approval:turn",
                "clarify:c-1",
            ]
            assert [item.prompt_id for item in service.list_active_prompts()] == [
                "approval:helper-1",
                "approval:helper-2",
            ]

        asyncio.run(_scenario())
