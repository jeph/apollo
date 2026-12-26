from __future__ import annotations

import dataclasses

import pydantic

from apollo_plugin.prompts import domain as prompts_domain
from apollo_plugin.rpc import domain as rpc_domain
from apollo_plugin.shared import validation

_PENDING_PROMPT = pydantic.TypeAdapter(rpc_domain.PendingPrompt)


def active_prompt_to_rpc(
    prompt: prompts_domain.ActivePrompt,
) -> rpc_domain.PendingPrompt:
    with validation.hidden_input():
        return _PENDING_PROMPT.validate_python(dataclasses.asdict(prompt))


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
    ) -> None:
        try:
            await self._prompt_service.respond(
                prompts_domain.RespondPromptRequest(**vars(request)),
            )
        except prompts_domain.InvalidPromptParamsError as exc:
            raise rpc_domain.InvalidParamsError(exc.details) from exc
        except prompts_domain.PromptNotFoundError as exc:
            raise rpc_domain.NotFoundError(exc.details) from exc
        except prompts_domain.PromptConflictError as exc:
            raise rpc_domain.ConflictError(exc.details) from exc
