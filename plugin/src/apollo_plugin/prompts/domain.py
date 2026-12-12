from __future__ import annotations

import dataclasses
import enum
import json
import re
from typing import TYPE_CHECKING, Protocol

from apollo_plugin.chat import activity
from apollo_plugin.chat import domain as chat_domain

if TYPE_CHECKING:
    import datetime as dt
    from collections.abc import Callable, Sequence

DEFAULT_CLARIFY_SKIP_HINT = 'Reply "skip" to skip this question.'
RECOMMENDED_CHOICE_SUFFIX = "(Recommended)"
DEFAULT_GENERIC_APPROVAL_REASON = "dangerous command"

CLARIFY_PROMPT_ID_PREFIX = "clarify:"
APPROVAL_PROMPT_ID_PREFIX = "approval:"

MAX_PROMPT_ID_LENGTH = chat_domain.MAX_IDENTIFIER_LENGTH
MAX_PROMPT_TEXT_BYTES = chat_domain.MAX_MESSAGE_TEXT_BYTES
MAX_RESPONSE_TEXT_BYTES = chat_domain.MAX_MESSAGE_TEXT_BYTES
MAX_RESPONSE_CHOICES = 16

_PROMPT_ID_PATTERN = re.compile(
    rf"^[A-Za-z0-9][A-Za-z0-9._:-]{{0,{MAX_PROMPT_ID_LENGTH - 1}}}$",
)


class PromptKind(enum.StrEnum):
    QUESTION = "question"
    APPROVAL = "approval"


class PromptActionStyle(enum.StrEnum):
    PRIMARY = "primary"
    SECONDARY = "secondary"
    DANGER = "danger"


class PromptCloseReason(enum.StrEnum):
    ANSWERED = "answered"
    SKIPPED = "skipped"
    TIMED_OUT = "timed_out"
    CANCELLED = "cancelled"


class ApprovalDecision(enum.StrEnum):
    ONCE = "once"
    SESSION = "session"
    ALWAYS = "always"
    DENY = "deny"


class PromptError(Exception):
    def __init__(self, details: str) -> None:
        super().__init__(details)
        self.details = details


class InvalidPromptParamsError(PromptError):
    pass


class PromptNotFoundError(PromptError):
    pass


class PromptConflictError(PromptError):
    pass


@dataclasses.dataclass(frozen=True)
class PromptChoice:
    label: str
    recommended: bool = False


@dataclasses.dataclass(frozen=True)
class QuestionPrompt:
    question: str
    choices: tuple[PromptChoice, ...] = ()
    multi_select: bool = False
    allow_free_text: bool = True
    allow_skip: bool = True


@dataclasses.dataclass(frozen=True)
class ApprovalAction:
    label: str
    choice: ApprovalDecision
    style: PromptActionStyle


@dataclasses.dataclass(frozen=True)
class ApprovalPrompt:
    command: str
    reason: str | None = None
    actions: tuple[ApprovalAction, ...] = ()
    smart_denied: bool = False
    timeout_seconds: int | None = None


@dataclasses.dataclass(frozen=True)
class ActivePrompt:
    prompt_id: str
    conversation_id: str
    kind: PromptKind
    timestamp_ms: int
    question: QuestionPrompt | None = None
    approval: ApprovalPrompt | None = None


@dataclasses.dataclass(frozen=True)
class PromptClosedEvent:
    prompt_id: str
    conversation_id: str
    kind: PromptKind
    reason: PromptCloseReason
    timestamp_ms: int


@dataclasses.dataclass(frozen=True)
class OpenQuestionInput:
    clarify_id: str
    conversation_id: str
    session_key: str
    raw_question: str
    raw_choices: Sequence[str] | None = None
    multi_select: bool = False
    extra_skip_hints: Sequence[str] = ()


@dataclasses.dataclass(frozen=True)
class RawApprovalAction:
    label: str
    choice: str
    style: str = ""


@dataclasses.dataclass(frozen=True)
class OpenApprovalInput:
    conversation_id: str
    session_key: str
    command: str
    raw_actions: Sequence[RawApprovalAction]
    request_id: str | None = None
    raw_reason: str | None = None
    smart_denied: bool = False
    timeout_seconds: int | None = None
    generic_reasons: Sequence[str] = ()


@dataclasses.dataclass(frozen=True)
class RespondPromptRequest:
    prompt_id: str
    conversation_id: str
    choice: str | None = None
    choices: tuple[str, ...] | None = None
    text: str | None = None
    skip: bool = False
    cancel: bool = False


@dataclasses.dataclass(frozen=True)
class RespondPromptResult:
    prompt_id: str
    conversation_id: str
    accepted: bool
    reason: PromptCloseReason


class ClarifyResolver(Protocol):
    def resolve_clarify(self, clarify_id: str, response: str) -> bool: ...

    def resolve_clarify_skip(self, clarify_id: str) -> bool: ...


class ApprovalResolver(Protocol):
    def resolve_approval(
        self,
        session_key: str,
        choice: ApprovalDecision,
        *,
        request_id: str | None,
    ) -> bool: ...


class PromptEventPublisher(Protocol):
    async def publish_prompt(self, prompt: ActivePrompt) -> None: ...

    async def publish_prompt_closed(self, event: PromptClosedEvent) -> None: ...


@dataclasses.dataclass(frozen=True)
class PromptDependencies:
    clarify_resolver: ClarifyResolver
    approval_resolver: ApprovalResolver
    event_publisher: PromptEventPublisher
    clock: Callable[[], dt.datetime]
    id_factory: Callable[[], str]


@dataclasses.dataclass(frozen=True)
class _PendingPromptEntry:
    prompt: ActivePrompt
    session_key: str
    hermes_id: str | None


def build_clarify_prompt_id(clarify_id: str) -> str:
    return f"{CLARIFY_PROMPT_ID_PREFIX}{clarify_id}"


def build_approval_prompt_id(request_id: str) -> str:
    return f"{APPROVAL_PROMPT_ID_PREFIX}{request_id}"


def validate_prompt_id(raw: str) -> str:
    if not raw or len(raw) > MAX_PROMPT_ID_LENGTH:
        msg = f"prompt_id must be 1..{MAX_PROMPT_ID_LENGTH} characters"
        raise InvalidPromptParamsError(msg)
    if _PROMPT_ID_PATTERN.match(raw) is None:
        msg = "prompt_id contains invalid characters"
        raise InvalidPromptParamsError(msg)
    return raw


def strip_clarify_skip_hint(
    raw_question: str,
    *,
    extra_skip_hints: Sequence[str] = (),
) -> str:
    hints = {DEFAULT_CLARIFY_SKIP_HINT.strip().casefold()}
    for hint in extra_skip_hints:
        stripped = hint.strip()
        if stripped:
            hints.add(stripped.casefold())

    lines = raw_question.splitlines()
    while lines and (not lines[-1].strip() or lines[-1].strip().casefold() in hints):
        lines.pop()
    return "\n".join(lines).strip()


def _parse_clarify_choice(raw_choice: str) -> PromptChoice | None:
    stripped = raw_choice.strip()
    if not stripped:
        return None
    suffix_lower = RECOMMENDED_CHOICE_SUFFIX.casefold()
    if not stripped.casefold().endswith(suffix_lower):
        return PromptChoice(label=stripped, recommended=False)
    without_suffix = stripped[: -len(RECOMMENDED_CHOICE_SUFFIX)].strip()
    if not without_suffix:
        return PromptChoice(label=stripped, recommended=False)
    return PromptChoice(label=without_suffix, recommended=True)


def parse_clarify_choices(
    raw_choices: Sequence[str] | None,
) -> tuple[PromptChoice, ...]:
    if raw_choices is None or not raw_choices:
        return ()

    parsed = [_parse_clarify_choice(raw_choice) for raw_choice in raw_choices]
    return tuple(choice for choice in parsed if choice is not None)


def normalize_approval_reason(
    raw_reason: str | None,
    *,
    generic_reasons: Sequence[str] = (),
) -> str | None:
    if raw_reason is None:
        return None
    stripped = raw_reason.strip()
    if not stripped:
        return None

    omitted = {DEFAULT_GENERIC_APPROVAL_REASON.casefold()}
    for candidate in generic_reasons:
        cleaned = candidate.strip()
        if cleaned:
            omitted.add(cleaned.casefold())
    if stripped.casefold() in omitted:
        return None
    return stripped


def map_approval_action_style(raw_style: str) -> PromptActionStyle:
    normalized = raw_style.strip().casefold()
    if normalized == PromptActionStyle.PRIMARY.value:
        return PromptActionStyle.PRIMARY
    if normalized == PromptActionStyle.DANGER.value:
        return PromptActionStyle.DANGER
    return PromptActionStyle.SECONDARY


def parse_approval_actions(
    raw_actions: Sequence[RawApprovalAction],
) -> tuple[ApprovalAction, ...]:
    actions: list[ApprovalAction] = []
    for raw in raw_actions:
        label = raw.label.strip()
        choice_raw = raw.choice.strip().casefold()
        if not label:
            continue
        try:
            decision = ApprovalDecision(choice_raw)
        except ValueError:
            continue
        actions.append(
            ApprovalAction(
                label=label,
                choice=decision,
                style=map_approval_action_style(raw.style),
            ),
        )
    return tuple(actions)


class PromptService:
    def __init__(self, deps: PromptDependencies) -> None:
        self._clarify_resolver = deps.clarify_resolver
        self._approval_resolver = deps.approval_resolver
        self._event_publisher = deps.event_publisher
        self._clock = deps.clock
        self._id_factory = deps.id_factory
        self._active_prompts: dict[str, _PendingPromptEntry] = {}

    def list_active_prompts(self) -> tuple[ActivePrompt, ...]:
        return tuple(entry.prompt for entry in self._active_prompts.values())

    def has_active_prompt(self, conversation_id: str) -> bool:
        return any(
            entry.prompt.conversation_id == conversation_id
            for entry in self._active_prompts.values()
        )

    def find_conversation_for_hermes_prompt(
        self,
        *,
        kind: PromptKind,
        hermes_id: str,
    ) -> str | None:
        prompt_id = _prompt_id_for_hermes_id(kind, hermes_id)
        entry = self._active_prompts.get(prompt_id)
        return entry.prompt.conversation_id if entry is not None else None

    async def open_question(self, spec: OpenQuestionInput) -> ActivePrompt:
        conversation_id = _validate_conversation_id(spec.conversation_id)
        clarify_id = spec.clarify_id.strip()
        if not clarify_id:
            msg = "clarify_id must not be empty"
            raise InvalidPromptParamsError(msg)

        prompt_id = validate_prompt_id(build_clarify_prompt_id(clarify_id))
        question_text = activity.truncate_utf8_text(
            strip_clarify_skip_hint(
                spec.raw_question,
                extra_skip_hints=spec.extra_skip_hints,
            ),
            max_bytes=MAX_PROMPT_TEXT_BYTES,
        )
        choices = parse_clarify_choices(spec.raw_choices)
        multi_select = bool(spec.multi_select and choices)
        prompt = ActivePrompt(
            prompt_id=prompt_id,
            conversation_id=conversation_id,
            kind=PromptKind.QUESTION,
            timestamp_ms=self._now_ms(),
            question=QuestionPrompt(
                question=question_text,
                choices=choices,
                multi_select=multi_select,
                allow_free_text=True,
                allow_skip=True,
            ),
        )
        self._active_prompts[prompt_id] = _PendingPromptEntry(
            prompt=prompt,
            session_key=spec.session_key,
            hermes_id=clarify_id,
        )
        await self._event_publisher.publish_prompt(prompt)
        return prompt

    async def open_approval(self, spec: OpenApprovalInput) -> ActivePrompt:
        conversation_id = _validate_conversation_id(spec.conversation_id)
        request_id = (
            spec.request_id.strip()
            if spec.request_id is not None and spec.request_id.strip()
            else None
        )
        raw_prompt_id = build_approval_prompt_id(
            request_id if request_id is not None else self._id_factory(),
        )
        prompt_id = validate_prompt_id(raw_prompt_id)
        command = activity.truncate_utf8_text(
            spec.command,
            max_bytes=MAX_PROMPT_TEXT_BYTES,
        )
        reason = normalize_approval_reason(
            spec.raw_reason,
            generic_reasons=spec.generic_reasons,
        )
        actions = parse_approval_actions(spec.raw_actions)
        timeout_seconds = (
            spec.timeout_seconds
            if spec.timeout_seconds is not None and spec.timeout_seconds > 0
            else None
        )
        prompt = ActivePrompt(
            prompt_id=prompt_id,
            conversation_id=conversation_id,
            kind=PromptKind.APPROVAL,
            timestamp_ms=self._now_ms(),
            approval=ApprovalPrompt(
                command=command,
                reason=reason,
                actions=actions,
                smart_denied=spec.smart_denied,
                timeout_seconds=timeout_seconds,
            ),
        )
        self._active_prompts[prompt_id] = _PendingPromptEntry(
            prompt=prompt,
            session_key=spec.session_key,
            hermes_id=request_id,
        )
        await self._event_publisher.publish_prompt(prompt)
        return prompt

    async def respond(self, request: RespondPromptRequest) -> RespondPromptResult:
        prompt_id = validate_prompt_id(request.prompt_id)
        conversation_id = _validate_conversation_id(request.conversation_id)

        entry = self._active_prompts.get(prompt_id)
        if entry is None:
            msg = f"prompt {prompt_id!r} is not active"
            raise PromptNotFoundError(msg)
        if entry.prompt.conversation_id != conversation_id:
            msg = "conversation_id does not match active prompt"
            raise InvalidPromptParamsError(msg)

        if entry.prompt.kind is PromptKind.QUESTION:
            return await self._respond_to_question(entry, request)
        return await self._respond_to_approval(entry, request)

    async def close_prompt_by_hermes_id(
        self,
        *,
        kind: PromptKind,
        hermes_id: str,
        reason: PromptCloseReason,
    ) -> bool:
        prompt_id = _prompt_id_for_hermes_id(kind, hermes_id)
        entry = self._active_prompts.pop(prompt_id, None)
        if entry is None:
            return False
        await self._publish_closed(entry.prompt, reason=reason)
        return True

    async def close_prompts_for_conversation(
        self,
        conversation_id: str,
        *,
        reason: PromptCloseReason,
    ) -> int:
        matching_ids = [
            prompt_id
            for prompt_id, entry in self._active_prompts.items()
            if entry.prompt.conversation_id == conversation_id
        ]
        entries = [
            entry
            for prompt_id in matching_ids
            if (entry := self._active_prompts.pop(prompt_id, None)) is not None
        ]
        for entry in entries:
            await self._publish_closed(entry.prompt, reason=reason)
        return len(entries)

    def clear_conversation_prompts(self, conversation_id: str) -> None:
        matching_ids = [
            prompt_id
            for prompt_id, entry in self._active_prompts.items()
            if entry.prompt.conversation_id == conversation_id
        ]
        for prompt_id in matching_ids:
            self._active_prompts.pop(prompt_id, None)

    def close(self) -> None:
        self._active_prompts.clear()

    async def _respond_to_question(
        self,
        entry: _PendingPromptEntry,
        request: RespondPromptRequest,
    ) -> RespondPromptResult:
        question = entry.prompt.question
        if question is None or entry.hermes_id is None:
            msg = "question prompt state is incomplete"
            raise PromptConflictError(msg)
        if request.cancel:
            msg = "cancel is not supported for question prompts; use skip"
            raise InvalidPromptParamsError(msg)

        resolution = _resolve_question_answer(question, request)
        self._active_prompts.pop(entry.prompt.prompt_id, None)

        if resolution.skipped:
            resolved = self._clarify_resolver.resolve_clarify_skip(entry.hermes_id)
            close_reason = PromptCloseReason.SKIPPED
        else:
            resolved = self._clarify_resolver.resolve_clarify(
                entry.hermes_id,
                resolution.payload,
            )
            close_reason = PromptCloseReason.ANSWERED

        if not resolved:
            await self._publish_closed(entry.prompt, reason=PromptCloseReason.TIMED_OUT)
            msg = f"prompt {entry.prompt.prompt_id!r} is no longer pending"
            raise PromptConflictError(msg)

        await self._publish_closed(entry.prompt, reason=close_reason)
        return RespondPromptResult(
            prompt_id=entry.prompt.prompt_id,
            conversation_id=entry.prompt.conversation_id,
            accepted=True,
            reason=close_reason,
        )

    async def _respond_to_approval(
        self,
        entry: _PendingPromptEntry,
        request: RespondPromptRequest,
    ) -> RespondPromptResult:
        approval = entry.prompt.approval
        if approval is None:
            msg = "approval prompt state is incomplete"
            raise PromptConflictError(msg)
        decision = _resolve_approval_decision(approval, request)
        self._active_prompts.pop(entry.prompt.prompt_id, None)

        resolved = self._approval_resolver.resolve_approval(
            entry.session_key,
            decision,
            request_id=entry.hermes_id,
        )
        if not resolved:
            await self._publish_closed(entry.prompt, reason=PromptCloseReason.TIMED_OUT)
            msg = f"prompt {entry.prompt.prompt_id!r} is no longer pending"
            raise PromptConflictError(msg)

        await self._publish_closed(entry.prompt, reason=PromptCloseReason.ANSWERED)
        return RespondPromptResult(
            prompt_id=entry.prompt.prompt_id,
            conversation_id=entry.prompt.conversation_id,
            accepted=True,
            reason=PromptCloseReason.ANSWERED,
        )

    async def _publish_closed(
        self,
        prompt: ActivePrompt,
        *,
        reason: PromptCloseReason,
    ) -> None:
        await self._event_publisher.publish_prompt_closed(
            PromptClosedEvent(
                prompt_id=prompt.prompt_id,
                conversation_id=prompt.conversation_id,
                kind=prompt.kind,
                reason=reason,
                timestamp_ms=self._now_ms(),
            ),
        )

    def _now_ms(self) -> int:
        return chat_domain.datetime_to_epoch_ms(self._clock())


@dataclasses.dataclass(frozen=True)
class _QuestionResolution:
    skipped: bool
    payload: str = ""


def _resolve_question_answer(
    question: QuestionPrompt,
    request: RespondPromptRequest,
) -> _QuestionResolution:
    provided_modes = sum(
        (
            1 if request.skip else 0,
            1 if request.choice is not None else 0,
            1 if request.choices is not None else 0,
            1 if request.text is not None else 0,
        ),
    )
    if provided_modes != 1:
        msg = "provide exactly one of skip, choice, choices, or text"
        raise InvalidPromptParamsError(msg)

    if request.skip:
        return _QuestionResolution(skipped=True)
    if request.choice is not None:
        return _resolve_single_choice(question, request.choice)
    if request.choices is not None:
        return _resolve_multi_choices(question, request.choices)
    if request.text is not None:
        return _resolve_free_text(question, request.text)

    msg = "provide exactly one of skip, choice, choices, or text"
    raise InvalidPromptParamsError(msg)


def _resolve_single_choice(
    question: QuestionPrompt,
    raw_choice: str,
) -> _QuestionResolution:
    if not question.choices:
        msg = "question does not offer selectable choices; use text"
        raise InvalidPromptParamsError(msg)
    if question.multi_select:
        msg = "multi-select question requires choices list or text"
        raise InvalidPromptParamsError(msg)
    matched = _match_offered_choice(raw_choice, question.choices)
    if matched is None:
        msg = "choice does not match any offered option"
        raise InvalidPromptParamsError(msg)
    return _QuestionResolution(skipped=False, payload=matched)


def _resolve_multi_choices(
    question: QuestionPrompt,
    raw_choices: Sequence[str],
) -> _QuestionResolution:
    if not question.choices or not question.multi_select:
        msg = "choices list is only valid for multi-select questions"
        raise InvalidPromptParamsError(msg)
    if not raw_choices:
        msg = "choices must contain at least one option"
        raise InvalidPromptParamsError(msg)
    if len(raw_choices) > MAX_RESPONSE_CHOICES:
        msg = f"choices exceeds maximum of {MAX_RESPONSE_CHOICES} entries"
        raise InvalidPromptParamsError(msg)

    matched_labels: list[str] = []
    for raw_item in raw_choices:
        matched = _match_offered_choice(raw_item, question.choices)
        if matched is None:
            msg = f"choice {raw_item!r} does not match any offered option"
            raise InvalidPromptParamsError(msg)
        if matched not in matched_labels:
            matched_labels.append(matched)
    return _QuestionResolution(
        skipped=False,
        payload=json.dumps(matched_labels, ensure_ascii=False),
    )


def _resolve_free_text(
    question: QuestionPrompt,
    raw_text: str,
) -> _QuestionResolution:
    trimmed = raw_text.strip()
    if not trimmed:
        msg = "text must not be empty"
        raise InvalidPromptParamsError(msg)
    if len(trimmed.encode("utf-8")) > MAX_RESPONSE_TEXT_BYTES:
        msg = f"text exceeds maximum size of {MAX_RESPONSE_TEXT_BYTES} bytes"
        raise InvalidPromptParamsError(msg)
    if question.multi_select:
        return _QuestionResolution(
            skipped=False,
            payload=json.dumps([trimmed], ensure_ascii=False),
        )
    return _QuestionResolution(skipped=False, payload=trimmed)


def _match_offered_choice(
    raw_choice: str,
    offered: Sequence[PromptChoice],
) -> str | None:
    stripped = raw_choice.strip()
    if not stripped:
        return None
    for option in offered:
        if option.label == stripped:
            return option.label
    folded = stripped.casefold()
    for option in offered:
        if option.label.casefold() == folded:
            return option.label
    return None


def _resolve_approval_decision(
    approval: ApprovalPrompt,
    request: RespondPromptRequest,
) -> ApprovalDecision:
    if (
        request.skip
        or request.cancel
        or request.choices is not None
        or request.text is not None
    ):
        msg = "approval prompts only accept a single offered choice"
        raise InvalidPromptParamsError(msg)
    if request.choice is None:
        msg = "approval prompts require choice"
        raise InvalidPromptParamsError(msg)

    normalized = request.choice.strip().casefold()
    try:
        decision = ApprovalDecision(normalized)
    except ValueError as exc:
        msg = f"unsupported approval choice: {request.choice!r}"
        raise InvalidPromptParamsError(msg) from exc

    offered_decisions = {action.choice for action in approval.actions}
    if decision not in offered_decisions:
        msg = f"approval choice {decision.value!r} was not offered for this prompt"
        raise InvalidPromptParamsError(msg)
    return decision


def _validate_conversation_id(raw: str) -> str:
    try:
        return chat_domain.validate_conversation_id(raw)
    except chat_domain.InvalidChatParamsError as exc:
        raise InvalidPromptParamsError(exc.details) from exc


def _prompt_id_for_hermes_id(kind: PromptKind, hermes_id: str) -> str:
    if kind is PromptKind.QUESTION:
        return build_clarify_prompt_id(hermes_id)
    return build_approval_prompt_id(hermes_id)
