from __future__ import annotations

from typing import TYPE_CHECKING

if TYPE_CHECKING:
    from apollo_plugin.prompts import domain


class RecordingClarifyResolver:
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


class RecordingApprovalResolver:
    def __init__(self) -> None:
        self.pending: set[str] = set()
        self.decisions: list[tuple[str, domain.ApprovalDecision, str]] = []

    def is_approval_pending(self, session_key: str, request_id: str) -> bool:
        del session_key
        return request_id in self.pending

    def resolve_approval(
        self,
        session_key: str,
        choice: domain.ApprovalDecision,
        *,
        request_id: str,
    ) -> bool:
        self.decisions.append((session_key, choice, request_id))
        return True


class RecordingPromptPublisher:
    def __init__(self) -> None:
        self.opened: list[domain.ActivePrompt] = []
        self.closed: list[domain.PromptClosedEvent] = []

    async def publish_prompt(self, prompt: domain.ActivePrompt) -> None:
        self.opened.append(prompt)

    async def publish_prompt_closed(
        self,
        event: domain.PromptClosedEvent,
    ) -> None:
        self.closed.append(event)
