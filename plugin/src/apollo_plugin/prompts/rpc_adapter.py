from __future__ import annotations

from apollo_plugin.prompts import domain as prompts_domain
from apollo_plugin.rpc import domain as rpc_domain


def active_prompt_to_rpc(
    prompt: prompts_domain.ActivePrompt,
) -> rpc_domain.PendingPrompt:
    question = (
        rpc_domain.QuestionPrompt(
            question=prompt.question.question,
            choices=tuple(
                rpc_domain.PromptChoice(
                    label=choice.label,
                    recommended=choice.recommended,
                )
                for choice in prompt.question.choices
            ),
            multi_select=prompt.question.multi_select,
            allow_free_text=prompt.question.allow_free_text,
            allow_skip=prompt.question.allow_skip,
        )
        if prompt.question is not None
        else None
    )
    approval = (
        rpc_domain.ApprovalPrompt(
            command=prompt.approval.command,
            reason=prompt.approval.reason,
            actions=tuple(
                rpc_domain.ApprovalAction(
                    label=action.label,
                    choice=action.choice.value,
                    style=rpc_domain.PromptActionStyle(action.style.value),
                )
                for action in prompt.approval.actions
            ),
            smart_denied=prompt.approval.smart_denied,
            timeout_seconds=prompt.approval.timeout_seconds,
        )
        if prompt.approval is not None
        else None
    )
    model_picker = (
        rpc_domain.ModelPickerPrompt(
            current_model=prompt.model_picker.current_model,
            current_provider=prompt.model_picker.current_provider,
            current_provider_name=prompt.model_picker.current_provider_name,
            providers=tuple(
                rpc_domain.ModelPickerProvider(
                    slug=provider.slug,
                    name=provider.name,
                    is_current=provider.is_current,
                    total_models=provider.total_models,
                    plan_line=provider.plan_line,
                    models=tuple(
                        rpc_domain.ModelPickerModel(
                            model_id=model.model_id,
                            label=model.label,
                            is_current=model.is_current,
                            usage_badge=model.usage_badge,
                        )
                        for model in provider.models
                    ),
                )
                for provider in prompt.model_picker.providers
            ),
            timeout_seconds=prompt.model_picker.timeout_seconds,
        )
        if prompt.model_picker is not None
        else None
    )
    choice_picker = (
        rpc_domain.ChoicePickerPrompt(
            title=prompt.choice_picker.title,
            subtitle=prompt.choice_picker.subtitle,
            choices=tuple(
                rpc_domain.ChoicePickerOption(
                    value=option.value,
                    label=option.label,
                    is_current=option.is_current,
                )
                for option in prompt.choice_picker.choices
            ),
            allow_cancel=prompt.choice_picker.allow_cancel,
            is_offer=prompt.choice_picker.is_offer,
            timeout_seconds=prompt.choice_picker.timeout_seconds,
        )
        if prompt.choice_picker is not None
        else None
    )
    slash_confirm = (
        rpc_domain.SlashConfirmPrompt(
            title=prompt.slash_confirm.title,
            message=prompt.slash_confirm.message,
            actions=tuple(
                rpc_domain.SlashConfirmAction(
                    label=action.label,
                    choice=action.choice.value,
                    style=rpc_domain.PromptActionStyle(action.style.value),
                )
                for action in prompt.slash_confirm.actions
            ),
            timeout_seconds=prompt.slash_confirm.timeout_seconds,
        )
        if prompt.slash_confirm is not None
        else None
    )
    return rpc_domain.PendingPrompt(
        prompt_id=prompt.prompt_id,
        conversation_id=prompt.conversation_id,
        kind=rpc_domain.PromptKind(prompt.kind.value),
        timestamp_ms=prompt.timestamp_ms,
        question=question,
        approval=approval,
        model_picker=model_picker,
        choice_picker=choice_picker,
        slash_confirm=slash_confirm,
    )


class PromptRpcAdapter:
    def __init__(
        self,
        *,
        prompt_service: prompts_domain.PromptService,
    ) -> None:
        self._prompt_service = prompt_service

    async def handle_respond(
        self,
        request: rpc_domain.RespondRequest,
    ) -> rpc_domain.RespondResponse:
        try:
            result = await self._prompt_service.respond(
                prompts_domain.RespondPromptRequest(
                    prompt_id=request.prompt_id,
                    conversation_id=request.conversation_id,
                    choice=request.choice,
                    choices=request.choices,
                    provider=request.provider,
                    text=request.text,
                    skip=request.skip,
                    cancel=request.cancel,
                ),
            )
        except prompts_domain.InvalidPromptParamsError as exc:
            raise rpc_domain.InvalidParamsError(exc.details) from exc
        except prompts_domain.PromptNotFoundError as exc:
            raise rpc_domain.NotFoundError(exc.details) from exc
        except prompts_domain.PromptConflictError as exc:
            raise rpc_domain.ConflictError(exc.details) from exc

        return rpc_domain.RespondResponse(
            prompt_id=result.prompt_id,
            conversation_id=result.conversation_id,
            accepted=result.accepted,
            reason=rpc_domain.PromptCloseReason(result.reason.value),
        )
