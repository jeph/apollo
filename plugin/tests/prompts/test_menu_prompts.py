from __future__ import annotations

import asyncio
import datetime as dt
from typing import TYPE_CHECKING

import pytest

from apollo_plugin.prompts import domain as prompts_domain

if TYPE_CHECKING:
    from collections.abc import Callable, Coroutine


class _FakeClarifyResolver:
    def resolve_clarify(self, clarify_id: str, response: str) -> bool:
        del clarify_id, response
        return True

    def resolve_clarify_skip(self, clarify_id: str) -> bool:
        del clarify_id
        return True


class _FakeApprovalResolver:
    def resolve_approval(
        self,
        session_key: str,
        choice: prompts_domain.ApprovalDecision,
        *,
        request_id: str | None,
    ) -> bool:
        del session_key, choice, request_id
        return True

    def is_approval_pending(self, session_key: str, request_id: str) -> bool:
        del session_key, request_id
        return False


class _FakeSlashConfirmResolver:
    def __init__(
        self,
        *,
        resolved: bool = True,
        reply_text: str | None = "Confirmed.",
        pending: bool = True,
    ) -> None:
        self.resolved = resolved
        self.reply_text = reply_text
        self.pending = pending
        self.resolve_calls: list[
            tuple[str, str, prompts_domain.SlashConfirmDecision]
        ] = []
        self.clear_calls: list[tuple[str, str | None]] = []

    async def resolve_slash_confirm(
        self,
        session_key: str,
        confirm_id: str,
        choice: prompts_domain.SlashConfirmDecision,
    ) -> prompts_domain.SlashConfirmResolution:
        self.resolve_calls.append((session_key, confirm_id, choice))
        if not self.resolved:
            return prompts_domain.SlashConfirmResolution(resolved=False)
        self.pending = False
        return prompts_domain.SlashConfirmResolution(
            resolved=True,
            reply_text=self.reply_text,
        )

    def clear_slash_confirm(
        self,
        session_key: str,
        *,
        confirm_id: str | None = None,
    ) -> bool:
        self.clear_calls.append((session_key, confirm_id))
        self.pending = False
        return True

    def is_slash_confirm_pending(
        self,
        session_key: str,
        confirm_id: str,
    ) -> bool:
        del session_key, confirm_id
        return self.pending


class _FakeModelGuard:
    def __init__(
        self,
        warning: prompts_domain.ModelSelectionWarning | None = None,
    ) -> None:
        self.warning = warning
        self.checked: list[tuple[str, str]] = []

    async def check_model_selection(
        self,
        model_id: str,
        *,
        provider: str,
    ) -> prompts_domain.ModelSelectionWarning | None:
        self.checked.append((model_id, provider))
        return self.warning


class _FakeReplyPublisher:
    def __init__(self) -> None:
        self.replies: list[tuple[str, str]] = []

    async def publish_reply(self, conversation_id: str, content: str) -> None:
        self.replies.append((conversation_id, content))


class _FakeEventPublisher:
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


class _FakeTimerHandle:
    def __init__(self) -> None:
        self.cancelled = False

    def cancel(self) -> None:
        self.cancelled = True


class _FakeTimerScheduler:
    def __init__(self) -> None:
        self.scheduled: list[
            tuple[
                float, Callable[[], Coroutine[object, object, None]], _FakeTimerHandle
            ]
        ] = []

    def schedule_later(
        self,
        delay_seconds: float,
        callback: Callable[[], Coroutine[object, object, None]],
    ) -> prompts_domain.PromptTimerHandle:
        handle = _FakeTimerHandle()
        self.scheduled.append((delay_seconds, callback, handle))
        return handle

    async def fire_all_active(self) -> None:
        for _delay, callback, handle in list(self.scheduled):
            if not handle.cancelled:
                await callback()


def _make_service(
    *,
    slash_confirm_resolver: _FakeSlashConfirmResolver | None = None,
    model_selection_guard: _FakeModelGuard | None = None,
    reply_publisher: _FakeReplyPublisher | None = None,
    timer_scheduler: _FakeTimerScheduler | None = None,
) -> tuple[
    prompts_domain.PromptService,
    _FakeEventPublisher,
    _FakeReplyPublisher,
    _FakeTimerScheduler,
]:
    events = _FakeEventPublisher()
    replies = reply_publisher if reply_publisher is not None else _FakeReplyPublisher()
    scheduler = (
        timer_scheduler if timer_scheduler is not None else _FakeTimerScheduler()
    )
    counter = 0

    def _next_id() -> str:
        nonlocal counter
        counter += 1
        return f"id-{counter}"

    service = prompts_domain.PromptService(
        prompts_domain.PromptDependencies(
            clarify_resolver=_FakeClarifyResolver(),
            approval_resolver=_FakeApprovalResolver(),
            slash_confirm_resolver=(
                slash_confirm_resolver
                if slash_confirm_resolver is not None
                else _FakeSlashConfirmResolver()
            ),
            model_selection_guard=(
                model_selection_guard
                if model_selection_guard is not None
                else _FakeModelGuard()
            ),
            reply_publisher=replies,
            timer_scheduler=scheduler,
            event_publisher=events,
            clock=lambda: dt.datetime(2026, 12, 12, 12, 0, tzinfo=dt.UTC),
            id_factory=_next_id,
        ),
    )
    return service, events, replies, scheduler


class TestMenuPromptHelpers:
    def test_should_split_multiline_choice_picker_title_into_title_and_subtitle(
        self,
    ) -> None:
        title, subtitle = prompts_domain.split_choice_picker_title(
            "🧠 **Reasoning Settings**\n\n**Effort:** `medium`\n**Scope:** global\n",
        )

        assert title == "🧠 **Reasoning Settings**"
        assert subtitle == "**Effort:** `medium`\n**Scope:** global"

    def test_should_keep_single_line_choice_picker_title_with_none_subtitle(
        self,
    ) -> None:
        title, subtitle = prompts_domain.split_choice_picker_title(
            "Keep going on another model:",
        )

        assert title == "Keep going on another model:"
        assert subtitle is None

    def test_should_strip_trailing_text_fallback_line_from_slash_confirm_message(
        self,
    ) -> None:
        cleaned = prompts_domain.strip_slash_confirm_text_fallback(
            "⚠️ **Confirm /undo**\n\n"
            "This removes the last user/assistant exchange.\n\n"
            "_Text fallback: reply `/approve`, `/always`, or `/cancel`._\n",
        )

        assert cleaned == (
            "⚠️ **Confirm /undo**\n\nThis removes the last user/assistant exchange."
        )


class TestModelPickerPrompt:
    def test_should_open_select_and_deliver_confirmation_reply(self) -> None:
        async def _scenario() -> None:
            service, events, replies, scheduler = _make_service()
            selections: list[tuple[str, str, str]] = []

            async def _on_selected(
                chat_id: str,
                model_id: str,
                provider_slug: str,
            ) -> str:
                selections.append((chat_id, model_id, provider_slug))
                return f"Model switched to `{model_id}` on {provider_slug}"

            prompt = await service.open_model_picker(
                prompts_domain.OpenModelPickerInput(
                    conversation_id="conv-1",
                    session_key="apollo:dm:conv-1",
                    chat_id="conv-1",
                    current_model="claude-sonnet-4.5",
                    current_provider="anthropic",
                    current_provider_name="Anthropic",
                    raw_providers=(
                        prompts_domain.RawModelPickerProvider(
                            slug="anthropic",
                            name="Anthropic",
                            is_current=True,
                            total_models=2,
                            plan_line="50% weekly allowance used",
                            models=(
                                prompts_domain.RawModelPickerModel(
                                    model_id="claude-opus-4.5",
                                    usage_badge="3\u00d7",
                                ),
                                prompts_domain.RawModelPickerModel(
                                    model_id="claude-sonnet-4.5",
                                    usage_badge="1\u00d7",
                                ),
                            ),
                        ),
                        prompts_domain.RawModelPickerProvider(
                            slug="openrouter",
                            name="OpenRouter",
                            total_models=48,
                            models=(
                                prompts_domain.RawModelPickerModel(
                                    model_id="anthropic/claude-opus-4.5",
                                ),
                            ),
                        ),
                    ),
                    on_model_selected=_on_selected,
                ),
            )

            assert prompt.prompt_id == "model_picker:id-1"
            assert prompt.kind is prompts_domain.PromptKind.MODEL_PICKER
            assert prompt.model_picker == prompts_domain.ModelPickerPrompt(
                current_model="claude-sonnet-4.5",
                current_provider="anthropic",
                current_provider_name="Anthropic",
                providers=(
                    prompts_domain.ModelPickerProvider(
                        slug="anthropic",
                        name="Anthropic",
                        is_current=True,
                        total_models=2,
                        plan_line="50% weekly allowance used",
                        models=(
                            prompts_domain.ModelPickerModel(
                                model_id="claude-opus-4.5",
                                label="claude-opus-4.5",
                                is_current=False,
                                usage_badge="3\u00d7",
                            ),
                            prompts_domain.ModelPickerModel(
                                model_id="claude-sonnet-4.5",
                                label="claude-sonnet-4.5",
                                is_current=True,
                                usage_badge="1\u00d7",
                            ),
                        ),
                    ),
                    prompts_domain.ModelPickerProvider(
                        slug="openrouter",
                        name="OpenRouter",
                        is_current=False,
                        total_models=48,
                        plan_line=None,
                        models=(
                            prompts_domain.ModelPickerModel(
                                model_id="anthropic/claude-opus-4.5",
                                label="anthropic/claude-opus-4.5",
                                is_current=False,
                                usage_badge=None,
                            ),
                        ),
                    ),
                ),
                timeout_seconds=120,
            )
            assert len(scheduler.scheduled) == 1
            assert scheduler.scheduled[0][0] == 120.0

            result = await service.respond(
                prompts_domain.RespondPromptRequest(
                    prompt_id=prompt.prompt_id,
                    conversation_id="conv-1",
                    provider="ANTHROPIC",
                    choice="claude-opus-4.5",
                ),
            )

            assert result == prompts_domain.RespondPromptResult(
                prompt_id="model_picker:id-1",
                conversation_id="conv-1",
                accepted=True,
                reason=prompts_domain.PromptCloseReason.ANSWERED,
            )
            assert selections == [("conv-1", "claude-opus-4.5", "anthropic")]
            assert replies.replies == [
                ("conv-1", "Model switched to `claude-opus-4.5` on anthropic"),
            ]
            assert scheduler.scheduled[0][2].cancelled is True
            assert [event.reason for event in events.closed] == [
                prompts_domain.PromptCloseReason.ANSWERED,
            ]

        asyncio.run(_scenario())

    def test_should_open_guard_confirm_when_selection_warning_fires(self) -> None:
        async def _scenario() -> None:
            guard = _FakeModelGuard(
                warning=prompts_domain.ModelSelectionWarning(
                    kind="cost",
                    title="Expensive Model Warning",
                    model="claude-opus-4.5",
                    provider="anthropic",
                    message="This model costs 5\u00d7 more per token.",
                ),
            )
            service, events, replies, _scheduler = _make_service(
                model_selection_guard=guard,
            )
            selections: list[tuple[str, str, str]] = []

            async def _on_selected(
                chat_id: str,
                model_id: str,
                provider_slug: str,
            ) -> str:
                selections.append((chat_id, model_id, provider_slug))
                return "Model switched after warning."

            picker = await service.open_model_picker(
                prompts_domain.OpenModelPickerInput(
                    conversation_id="conv-1",
                    session_key="apollo:dm:conv-1",
                    chat_id="conv-1",
                    raw_providers=(
                        prompts_domain.RawModelPickerProvider(
                            slug="anthropic",
                            name="Anthropic",
                            models=(
                                prompts_domain.RawModelPickerModel(
                                    model_id="claude-opus-4.5",
                                ),
                            ),
                        ),
                    ),
                    on_model_selected=_on_selected,
                ),
            )

            picker_result = await service.respond(
                prompts_domain.RespondPromptRequest(
                    prompt_id=picker.prompt_id,
                    conversation_id="conv-1",
                    provider="anthropic",
                    choice="claude-opus-4.5",
                ),
            )

            assert picker_result.accepted is True
            assert picker_result.reason is prompts_domain.PromptCloseReason.ANSWERED
            assert selections == []
            assert guard.checked == [("claude-opus-4.5", "anthropic")]
            active = service.list_active_prompts()
            assert len(active) == 1
            confirm_prompt = active[0]
            assert confirm_prompt.kind is prompts_domain.PromptKind.SLASH_CONFIRM
            assert confirm_prompt.slash_confirm == prompts_domain.SlashConfirmPrompt(
                title="Expensive Model Warning",
                message="This model costs 5\u00d7 more per token.",
                actions=(
                    prompts_domain.SlashConfirmAction(
                        label="Switch anyway",
                        choice=prompts_domain.SlashConfirmDecision.ONCE,
                        style=prompts_domain.PromptActionStyle.DANGER,
                    ),
                    prompts_domain.SlashConfirmAction(
                        label="Cancel",
                        choice=prompts_domain.SlashConfirmDecision.CANCEL,
                        style=prompts_domain.PromptActionStyle.SECONDARY,
                    ),
                ),
                timeout_seconds=120,
            )

            confirm_result = await service.respond(
                prompts_domain.RespondPromptRequest(
                    prompt_id=confirm_prompt.prompt_id,
                    conversation_id="conv-1",
                    choice="once",
                ),
            )

            assert confirm_result.reason is prompts_domain.PromptCloseReason.ANSWERED
            assert selections == [("conv-1", "claude-opus-4.5", "anthropic")]
            assert replies.replies == [("conv-1", "Model switched after warning.")]
            assert len(events.closed) == 2

        asyncio.run(_scenario())

    def test_should_cancel_model_picker_and_reject_invalid_params(self) -> None:
        async def _scenario() -> None:
            service, _events, _replies, _scheduler = _make_service()
            called = False

            async def _on_selected(
                _chat_id: str,
                _model_id: str,
                _provider_slug: str,
            ) -> str:
                nonlocal called
                called = True
                return "switched"

            picker = await service.open_model_picker(
                prompts_domain.OpenModelPickerInput(
                    conversation_id="conv-1",
                    session_key="apollo:dm:conv-1",
                    chat_id="conv-1",
                    raw_providers=(
                        prompts_domain.RawModelPickerProvider(
                            slug="anthropic",
                            name="Anthropic",
                            models=(
                                prompts_domain.RawModelPickerModel(
                                    model_id="claude-sonnet-4.5",
                                ),
                            ),
                        ),
                    ),
                    on_model_selected=_on_selected,
                ),
            )

            with pytest.raises(prompts_domain.InvalidPromptParamsError):
                await service.respond(
                    prompts_domain.RespondPromptRequest(
                        prompt_id=picker.prompt_id,
                        conversation_id="conv-1",
                        choice="claude-sonnet-4.5",
                    ),
                )

            with pytest.raises(prompts_domain.InvalidPromptParamsError):
                await service.respond(
                    prompts_domain.RespondPromptRequest(
                        prompt_id=picker.prompt_id,
                        conversation_id="conv-1",
                        provider="anthropic",
                        choice="nonexistent",
                    ),
                )

            cancelled = await service.respond(
                prompts_domain.RespondPromptRequest(
                    prompt_id=picker.prompt_id,
                    conversation_id="conv-1",
                    cancel=True,
                ),
            )

            assert cancelled.reason is prompts_domain.PromptCloseReason.CANCELLED
            assert called is False
            assert service.list_active_prompts() == ()

        asyncio.run(_scenario())


class TestChoicePickerPrompt:
    def test_should_open_select_and_handle_usage_limit_offer(self) -> None:
        async def _scenario() -> None:
            service, events, replies, _scheduler = _make_service()
            picked: list[tuple[str, str]] = []

            async def _on_choice(chat_id: str, value: str) -> str:
                picked.append((chat_id, value))
                return f"Switched to {value} and retrying."

            prompt = await service.open_choice_picker(
                prompts_domain.OpenChoicePickerInput(
                    conversation_id="conv-limit",
                    session_key="apollo:dm:conv-limit",
                    chat_id="conv-limit",
                    raw_title="Keep going on another model:",
                    raw_choices=(
                        prompts_domain.RawChoicePickerOption(
                            value="claude-haiku-4.5",
                            label="Switch to claude-haiku-4.5 (cheaper)",
                        ),
                        prompts_domain.RawChoicePickerOption(
                            value="gpt-5-mini",
                            label="Switch to gpt-5-mini (own key)",
                        ),
                    ),
                    on_choice_selected=_on_choice,
                    is_offer=True,
                ),
            )

            assert prompt.kind is prompts_domain.PromptKind.CHOICE_PICKER
            assert prompt.choice_picker == prompts_domain.ChoicePickerPrompt(
                title="Keep going on another model:",
                subtitle=None,
                choices=(
                    prompts_domain.ChoicePickerOption(
                        value="claude-haiku-4.5",
                        label="Switch to claude-haiku-4.5 (cheaper)",
                        is_current=False,
                    ),
                    prompts_domain.ChoicePickerOption(
                        value="gpt-5-mini",
                        label="Switch to gpt-5-mini (own key)",
                        is_current=False,
                    ),
                ),
                allow_cancel=True,
                is_offer=True,
                timeout_seconds=120,
            )

            with pytest.raises(prompts_domain.InvalidPromptParamsError):
                await service.respond(
                    prompts_domain.RespondPromptRequest(
                        prompt_id=prompt.prompt_id,
                        conversation_id="conv-limit",
                        choice="unknown-model",
                    ),
                )

            result = await service.respond(
                prompts_domain.RespondPromptRequest(
                    prompt_id=prompt.prompt_id,
                    conversation_id="conv-limit",
                    choice="claude-haiku-4.5",
                ),
            )

            assert result.reason is prompts_domain.PromptCloseReason.ANSWERED
            assert picked == [("conv-limit", "claude-haiku-4.5")]
            assert replies.replies == [
                ("conv-limit", "Switched to claude-haiku-4.5 and retrying."),
            ]
            assert events.closed[0].reason is prompts_domain.PromptCloseReason.ANSWERED

        asyncio.run(_scenario())


class TestSlashConfirmPrompt:
    def test_should_resolve_once_and_always_through_hermes(self) -> None:
        async def _scenario() -> None:
            resolver = _FakeSlashConfirmResolver(reply_text="Started fresh session.")
            service, events, replies, _scheduler = _make_service(
                slash_confirm_resolver=resolver,
            )

            prompt = await service.open_slash_confirm(
                prompts_domain.OpenSlashConfirmInput(
                    conversation_id="conv-1",
                    session_key="apollo:dm:conv-1",
                    confirm_id="sc-1",
                    title="Confirm /new",
                    raw_message=(
                        "⚠️ **Confirm /new**\n\n"
                        "Start a fresh session.\n\n"
                        "_Text fallback: reply `/approve`, `/always`, or `/cancel`._"
                    ),
                ),
            )

            assert prompt.prompt_id == "slash_confirm:sc-1"
            assert prompt.slash_confirm == prompts_domain.SlashConfirmPrompt(
                title="Confirm /new",
                message="⚠️ **Confirm /new**\n\nStart a fresh session.",
                actions=(
                    prompts_domain.SlashConfirmAction(
                        label="Approve Once",
                        choice=prompts_domain.SlashConfirmDecision.ONCE,
                        style=prompts_domain.PromptActionStyle.PRIMARY,
                    ),
                    prompts_domain.SlashConfirmAction(
                        label="Always Approve",
                        choice=prompts_domain.SlashConfirmDecision.ALWAYS,
                        style=prompts_domain.PromptActionStyle.SECONDARY,
                    ),
                    prompts_domain.SlashConfirmAction(
                        label="Cancel",
                        choice=prompts_domain.SlashConfirmDecision.CANCEL,
                        style=prompts_domain.PromptActionStyle.SECONDARY,
                    ),
                ),
                timeout_seconds=300,
            )

            result = await service.respond(
                prompts_domain.RespondPromptRequest(
                    prompt_id="slash_confirm:sc-1",
                    conversation_id="conv-1",
                    choice="once",
                ),
            )

            assert result.reason is prompts_domain.PromptCloseReason.ANSWERED
            assert resolver.resolve_calls == [
                ("apollo:dm:conv-1", "sc-1", prompts_domain.SlashConfirmDecision.ONCE),
            ]
            assert replies.replies == [("conv-1", "Started fresh session.")]
            assert events.closed[-1].reason is prompts_domain.PromptCloseReason.ANSWERED

            await service.open_slash_confirm(
                prompts_domain.OpenSlashConfirmInput(
                    conversation_id="conv-1",
                    session_key="apollo:dm:conv-1",
                    confirm_id="sc-always",
                    title="Confirm /new",
                    raw_message="Start a fresh session.",
                ),
            )
            always_result = await service.respond(
                prompts_domain.RespondPromptRequest(
                    prompt_id="slash_confirm:sc-always",
                    conversation_id="conv-1",
                    choice="always",
                ),
            )

            assert always_result.reason is prompts_domain.PromptCloseReason.ANSWERED
            assert resolver.resolve_calls[-1] == (
                "apollo:dm:conv-1",
                "sc-always",
                prompts_domain.SlashConfirmDecision.ALWAYS,
            )

        asyncio.run(_scenario())

    def test_should_map_cancel_flag_to_hermes_cancel_decision(self) -> None:
        async def _scenario() -> None:
            resolver = _FakeSlashConfirmResolver(reply_text="Cancelled /undo.")
            service, events, replies, _scheduler = _make_service(
                slash_confirm_resolver=resolver,
            )
            await service.open_slash_confirm(
                prompts_domain.OpenSlashConfirmInput(
                    conversation_id="conv-1",
                    session_key="apollo:dm:conv-1",
                    confirm_id="sc-2",
                    title="Confirm /undo",
                    raw_message="Undo last turn?",
                ),
            )

            result = await service.respond(
                prompts_domain.RespondPromptRequest(
                    prompt_id="slash_confirm:sc-2",
                    conversation_id="conv-1",
                    cancel=True,
                ),
            )

            assert result.reason is prompts_domain.PromptCloseReason.CANCELLED
            assert resolver.resolve_calls == [
                (
                    "apollo:dm:conv-1",
                    "sc-2",
                    prompts_domain.SlashConfirmDecision.CANCEL,
                ),
            ]
            assert replies.replies == [("conv-1", "Cancelled /undo.")]
            assert (
                events.closed[-1].reason is prompts_domain.PromptCloseReason.CANCELLED
            )

        asyncio.run(_scenario())

    def test_should_raise_conflict_and_close_timed_out_when_hermes_expired(
        self,
    ) -> None:
        async def _scenario() -> None:
            resolver = _FakeSlashConfirmResolver(resolved=False)
            service, events, _replies, _scheduler = _make_service(
                slash_confirm_resolver=resolver,
            )
            await service.open_slash_confirm(
                prompts_domain.OpenSlashConfirmInput(
                    conversation_id="conv-1",
                    session_key="apollo:dm:conv-1",
                    confirm_id="sc-expired",
                    title="Confirm /reload mcp",
                    raw_message="Reload MCP?",
                ),
            )

            with pytest.raises(prompts_domain.PromptConflictError):
                await service.respond(
                    prompts_domain.RespondPromptRequest(
                        prompt_id="slash_confirm:sc-expired",
                        conversation_id="conv-1",
                        choice="once",
                    ),
                )

            assert (
                events.closed[-1].reason is prompts_domain.PromptCloseReason.TIMED_OUT
            )

        asyncio.run(_scenario())


class TestMenuLifecycleAndTimeouts:
    def test_should_preserve_menu_prompts_on_turn_complete_and_close_turn_prompts(
        self,
    ) -> None:
        async def _scenario() -> None:
            resolver = _FakeSlashConfirmResolver(pending=True)
            service, events, _replies, _scheduler = _make_service(
                slash_confirm_resolver=resolver,
            )

            await service.open_question(
                prompts_domain.OpenQuestionInput(
                    clarify_id="q-1",
                    conversation_id="conv-1",
                    session_key="apollo:dm:conv-1",
                    raw_question="Pick a time",
                ),
            )
            slash_prompt = await service.open_slash_confirm(
                prompts_domain.OpenSlashConfirmInput(
                    conversation_id="conv-1",
                    session_key="apollo:dm:conv-1",
                    confirm_id="sc-live",
                    title="Confirm /new",
                    raw_message="Start fresh?",
                ),
            )

            closed_count = await service.on_conversation_turn_completed("conv-1")

            assert closed_count == 1
            assert [p.prompt_id for p in service.list_active_prompts()] == [
                slash_prompt.prompt_id,
            ]
            assert [e.prompt_id for e in events.closed] == ["clarify:q-1"]

            resolver.pending = False
            closed_after_text_approve = await service.on_conversation_turn_completed(
                "conv-1",
            )

            assert closed_after_text_approve == 1
            assert service.list_active_prompts() == ()

        asyncio.run(_scenario())

    def test_should_expire_menu_prompts_and_clear_hermes_slash_confirm(self) -> None:
        async def _scenario() -> None:
            resolver = _FakeSlashConfirmResolver(pending=True)
            service, events, _replies, scheduler = _make_service(
                slash_confirm_resolver=resolver,
            )

            await service.open_slash_confirm(
                prompts_domain.OpenSlashConfirmInput(
                    conversation_id="conv-1",
                    session_key="apollo:dm:conv-1",
                    confirm_id="sc-timeout",
                    title="Confirm /reload mcp",
                    raw_message="Reload MCP?",
                    timeout_seconds=300,
                ),
            )

            await scheduler.fire_all_active()

            assert service.list_active_prompts() == ()
            assert resolver.clear_calls == [("apollo:dm:conv-1", "sc-timeout")]
            assert [event.reason for event in events.closed] == [
                prompts_domain.PromptCloseReason.TIMED_OUT,
            ]

        asyncio.run(_scenario())

    def test_should_supersede_prior_menu_prompt_in_same_conversation(self) -> None:
        async def _scenario() -> None:
            service, events, _replies, scheduler = _make_service()

            async def _noop(*_args: object) -> str:
                return "ok"

            first = await service.open_choice_picker(
                prompts_domain.OpenChoicePickerInput(
                    conversation_id="conv-1",
                    session_key="apollo:dm:conv-1",
                    chat_id="conv-1",
                    raw_title="Reasoning",
                    raw_choices=(prompts_domain.RawChoicePickerOption(value="high"),),
                    on_choice_selected=_noop,
                ),
            )
            other_conv = await service.open_choice_picker(
                prompts_domain.OpenChoicePickerInput(
                    conversation_id="conv-2",
                    session_key="apollo:dm:conv-2",
                    chat_id="conv-2",
                    raw_title="Fast",
                    raw_choices=(prompts_domain.RawChoicePickerOption(value="fast"),),
                    on_choice_selected=_noop,
                ),
            )
            second = await service.open_choice_picker(
                prompts_domain.OpenChoicePickerInput(
                    conversation_id="conv-1",
                    session_key="apollo:dm:conv-1",
                    chat_id="conv-1",
                    raw_title="Fast",
                    raw_choices=(prompts_domain.RawChoicePickerOption(value="fast"),),
                    on_choice_selected=_noop,
                ),
            )

            assert [p.prompt_id for p in service.list_active_prompts()] == [
                other_conv.prompt_id,
                second.prompt_id,
            ]
            assert scheduler.scheduled[0][2].cancelled is True
            assert [e.prompt_id for e in events.closed] == [first.prompt_id]
            assert events.closed[0].reason is prompts_domain.PromptCloseReason.CANCELLED

        asyncio.run(_scenario())
