from __future__ import annotations

import dataclasses
import enum
import json
import re
from typing import TYPE_CHECKING, Protocol, TypeVar

from apollo_plugin.chat import activity
from apollo_plugin.chat import domain as chat_domain
from apollo_plugin.shared import text

if TYPE_CHECKING:
    import datetime as dt
    from collections.abc import Awaitable, Callable, Coroutine, Sequence

DEFAULT_CLARIFY_SKIP_HINT = 'Reply "skip" to skip this question.'
RECOMMENDED_CHOICE_SUFFIX = "(Recommended)"
DEFAULT_GENERIC_APPROVAL_REASON = "dangerous command"

DEFAULT_PICKER_TIMEOUT_SECONDS = 120
DEFAULT_SLASH_CONFIRM_TIMEOUT_SECONDS = 300
DEFAULT_SLASH_CONFIRM_TITLE = "Confirm"
DEFAULT_SLASH_CONFIRM_APPROVE_ONCE_LABEL = "Approve Once"
DEFAULT_SLASH_CONFIRM_ALWAYS_APPROVE_LABEL = "Always Approve"
DEFAULT_SLASH_CONFIRM_CANCEL_LABEL = "Cancel"
DEFAULT_MODEL_GUARD_CONFIRM_TITLE = "Confirm Model Switch"
DEFAULT_MODEL_WARNING_CONFIRM_LABEL = "Switch anyway"

CLARIFY_PROMPT_ID_PREFIX = "clarify:"
APPROVAL_PROMPT_ID_PREFIX = "approval:"
MODEL_PICKER_PROMPT_ID_PREFIX = "model_picker:"
CHOICE_PICKER_PROMPT_ID_PREFIX = "choice_picker:"
SLASH_CONFIRM_PROMPT_ID_PREFIX = "slash_confirm:"

MAX_PROMPT_ID_LENGTH = chat_domain.MAX_IDENTIFIER_LENGTH
MAX_PROMPT_TEXT_BYTES = chat_domain.MAX_MESSAGE_TEXT_BYTES
MAX_RESPONSE_TEXT_BYTES = chat_domain.MAX_MESSAGE_TEXT_BYTES
MAX_RESPONSE_CHOICES = 16

_PROMPT_ID_PATTERN = re.compile(
    rf"^[A-Za-z0-9][A-Za-z0-9._:-]{{0,{MAX_PROMPT_ID_LENGTH - 1}}}$",
)
_TEXT_FALLBACK_LINE_PATTERN = re.compile(r"^_text fallback:.*_$", re.IGNORECASE)


class PromptKind(enum.StrEnum):
    QUESTION = "question"
    APPROVAL = "approval"
    MODEL_PICKER = "model_picker"
    CHOICE_PICKER = "choice_picker"
    SLASH_CONFIRM = "slash_confirm"


_TURN_BOUND_PROMPT_KINDS = frozenset({PromptKind.QUESTION, PromptKind.APPROVAL})
_MENU_PROMPT_KINDS = frozenset(
    {
        PromptKind.MODEL_PICKER,
        PromptKind.CHOICE_PICKER,
        PromptKind.SLASH_CONFIRM,
    },
)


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


class SlashConfirmDecision(enum.StrEnum):
    ONCE = "once"
    ALWAYS = "always"
    CANCEL = "cancel"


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
class ModelPickerModel:
    model_id: str
    label: str
    is_current: bool = False
    usage_badge: str | None = None


@dataclasses.dataclass(frozen=True)
class ModelPickerProvider:
    slug: str
    name: str
    is_current: bool = False
    total_models: int = 0
    plan_line: str | None = None
    models: tuple[ModelPickerModel, ...] = ()


@dataclasses.dataclass(frozen=True)
class ModelPickerPrompt:
    current_model: str | None = None
    current_provider: str | None = None
    current_provider_name: str | None = None
    providers: tuple[ModelPickerProvider, ...] = ()
    timeout_seconds: int | None = None


@dataclasses.dataclass(frozen=True)
class ChoicePickerOption:
    value: str
    label: str
    is_current: bool = False


@dataclasses.dataclass(frozen=True)
class ChoicePickerPrompt:
    title: str
    subtitle: str | None = None
    choices: tuple[ChoicePickerOption, ...] = ()
    allow_cancel: bool = True
    is_offer: bool = False
    timeout_seconds: int | None = None


@dataclasses.dataclass(frozen=True)
class SlashConfirmAction:
    label: str
    choice: SlashConfirmDecision
    style: PromptActionStyle


@dataclasses.dataclass(frozen=True)
class SlashConfirmPrompt:
    title: str
    message: str
    actions: tuple[SlashConfirmAction, ...] = ()
    timeout_seconds: int | None = None


@dataclasses.dataclass(frozen=True)
class ModelSelectionWarning:
    kind: str
    title: str
    model: str
    provider: str
    message: str


@dataclasses.dataclass(frozen=True)
class SlashConfirmResolution:
    resolved: bool
    reply_text: str | None = None


@dataclasses.dataclass(frozen=True)
class ActivePrompt:
    prompt_id: str
    conversation_id: str
    kind: PromptKind
    timestamp_ms: int
    question: QuestionPrompt | None = None
    approval: ApprovalPrompt | None = None
    model_picker: ModelPickerPrompt | None = None
    choice_picker: ChoicePickerPrompt | None = None
    slash_confirm: SlashConfirmPrompt | None = None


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
class RawModelPickerModel:
    model_id: str
    label: str = ""
    usage_badge: str | None = None


@dataclasses.dataclass(frozen=True)
class RawModelPickerProvider:
    slug: str
    name: str = ""
    is_current: bool = False
    total_models: int | None = None
    plan_line: str | None = None
    models: Sequence[RawModelPickerModel] = ()


@dataclasses.dataclass(frozen=True)
class OpenModelPickerInput:
    conversation_id: str
    session_key: str
    chat_id: str
    raw_providers: Sequence[RawModelPickerProvider]
    on_model_selected: Callable[[str, str, str], Awaitable[str | None]]
    current_model: str | None = None
    current_provider: str | None = None
    current_provider_name: str | None = None
    timeout_seconds: int | None = DEFAULT_PICKER_TIMEOUT_SECONDS
    warning_confirm_label: str = DEFAULT_MODEL_WARNING_CONFIRM_LABEL
    cancel_label: str = DEFAULT_SLASH_CONFIRM_CANCEL_LABEL


@dataclasses.dataclass(frozen=True)
class RawChoicePickerOption:
    value: str
    label: str = ""
    is_current: bool = False


@dataclasses.dataclass(frozen=True)
class OpenChoicePickerInput:
    conversation_id: str
    session_key: str
    chat_id: str
    raw_title: str
    raw_choices: Sequence[RawChoicePickerOption]
    on_choice_selected: Callable[[str, str], Awaitable[str | None]]
    is_offer: bool = False
    timeout_seconds: int | None = DEFAULT_PICKER_TIMEOUT_SECONDS


@dataclasses.dataclass(frozen=True)
class OpenSlashConfirmInput:
    conversation_id: str
    session_key: str
    confirm_id: str
    title: str
    raw_message: str
    approve_once_label: str = DEFAULT_SLASH_CONFIRM_APPROVE_ONCE_LABEL
    always_approve_label: str = DEFAULT_SLASH_CONFIRM_ALWAYS_APPROVE_LABEL
    cancel_label: str = DEFAULT_SLASH_CONFIRM_CANCEL_LABEL
    timeout_seconds: int | None = DEFAULT_SLASH_CONFIRM_TIMEOUT_SECONDS


@dataclasses.dataclass(frozen=True)
class RespondPromptRequest:
    prompt_id: str
    conversation_id: str
    choice: str | None = None
    choices: tuple[str, ...] | None = None
    provider: str | None = None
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


class SlashConfirmResolver(Protocol):
    async def resolve_slash_confirm(
        self,
        session_key: str,
        confirm_id: str,
        choice: SlashConfirmDecision,
    ) -> SlashConfirmResolution: ...

    def clear_slash_confirm(
        self,
        session_key: str,
        *,
        confirm_id: str | None = None,
    ) -> bool: ...

    def is_slash_confirm_pending(
        self,
        session_key: str,
        confirm_id: str,
    ) -> bool: ...


class ModelSelectionGuard(Protocol):
    async def check_model_selection(
        self,
        model_id: str,
        *,
        provider: str,
    ) -> ModelSelectionWarning | None: ...


class PromptReplyPublisher(Protocol):
    async def publish_reply(
        self,
        conversation_id: str,
        content: str,
    ) -> None: ...


class PromptTimerHandle(Protocol):
    def cancel(self) -> None: ...


class PromptTimerScheduler(Protocol):
    def schedule_later(
        self,
        delay_seconds: float,
        callback: Callable[[], Coroutine[object, object, None]],
    ) -> PromptTimerHandle: ...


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
    slash_confirm_resolver: SlashConfirmResolver | None = None
    model_selection_guard: ModelSelectionGuard | None = None
    reply_publisher: PromptReplyPublisher | None = None
    timer_scheduler: PromptTimerScheduler | None = None


@dataclasses.dataclass
class _PendingPromptEntry:
    prompt: ActivePrompt
    session_key: str
    hermes_id: str | None
    chat_id: str = ""
    on_model_selected: Callable[[str, str, str], Awaitable[str | None]] | None = None
    on_choice_selected: Callable[[str, str], Awaitable[str | None]] | None = None
    on_deferred_confirm: Callable[[], Awaitable[str | None]] | None = None
    warning_confirm_label: str = DEFAULT_MODEL_WARNING_CONFIRM_LABEL
    cancel_label: str = DEFAULT_SLASH_CONFIRM_CANCEL_LABEL
    timeout_handle: PromptTimerHandle | None = None


def build_clarify_prompt_id(clarify_id: str) -> str:
    return f"{CLARIFY_PROMPT_ID_PREFIX}{clarify_id}"


def build_approval_prompt_id(request_id: str) -> str:
    return f"{APPROVAL_PROMPT_ID_PREFIX}{request_id}"


def build_model_picker_prompt_id(picker_id: str) -> str:
    return f"{MODEL_PICKER_PROMPT_ID_PREFIX}{picker_id}"


def build_choice_picker_prompt_id(picker_id: str) -> str:
    return f"{CHOICE_PICKER_PROMPT_ID_PREFIX}{picker_id}"


def build_slash_confirm_prompt_id(confirm_id: str) -> str:
    return f"{SLASH_CONFIRM_PROMPT_ID_PREFIX}{confirm_id}"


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


def split_choice_picker_title(raw_title: str) -> tuple[str, str | None]:
    lines = raw_title.splitlines()
    first_index: int | None = None
    for index, line in enumerate(lines):
        if line.strip():
            first_index = index
            break
    if first_index is None:
        return ("", None)
    title = activity.truncate_utf8_text(
        lines[first_index].strip(),
        max_bytes=MAX_PROMPT_TEXT_BYTES,
    )
    remaining = "\n".join(lines[first_index + 1 :]).strip()
    subtitle = (
        activity.truncate_utf8_text(remaining, max_bytes=MAX_PROMPT_TEXT_BYTES)
        if remaining
        else None
    )
    return (title, subtitle)


def strip_slash_confirm_text_fallback(raw_message: str) -> str:
    lines = raw_message.splitlines()
    while lines:
        stripped = lines[-1].strip()
        if not stripped or _TEXT_FALLBACK_LINE_PATTERN.match(stripped) is not None:
            lines.pop()
            continue
        break
    return "\n".join(lines).strip()


class PromptService:
    def __init__(self, deps: PromptDependencies) -> None:
        self._clarify_resolver = deps.clarify_resolver
        self._approval_resolver = deps.approval_resolver
        self._slash_confirm_resolver = deps.slash_confirm_resolver
        self._model_selection_guard = deps.model_selection_guard
        self._reply_publisher = deps.reply_publisher
        self._timer_scheduler = deps.timer_scheduler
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

    async def open_model_picker(self, spec: OpenModelPickerInput) -> ActivePrompt:
        conversation_id = _validate_conversation_id(spec.conversation_id)
        current_model = text.normalize_optional_text(spec.current_model)
        current_provider = text.normalize_optional_text(spec.current_provider)
        providers = _build_model_picker_providers(
            spec.raw_providers,
            current_model=current_model,
            current_provider=current_provider,
        )
        if not providers:
            msg = "model picker requires at least one provider"
            raise InvalidPromptParamsError(msg)

        current_provider_name = _resolve_current_provider_name(
            spec.current_provider_name,
            current_provider=current_provider,
            providers=providers,
        )
        timeout_seconds = _normalize_timeout(spec.timeout_seconds)
        await self._close_menu_prompts_for_conversation(
            conversation_id,
            reason=PromptCloseReason.CANCELLED,
        )

        prompt_id = validate_prompt_id(build_model_picker_prompt_id(self._id_factory()))
        prompt = ActivePrompt(
            prompt_id=prompt_id,
            conversation_id=conversation_id,
            kind=PromptKind.MODEL_PICKER,
            timestamp_ms=self._now_ms(),
            model_picker=ModelPickerPrompt(
                current_model=current_model,
                current_provider=current_provider,
                current_provider_name=current_provider_name,
                providers=providers,
                timeout_seconds=timeout_seconds,
            ),
        )
        entry = _PendingPromptEntry(
            prompt=prompt,
            session_key=spec.session_key,
            hermes_id=None,
            chat_id=spec.chat_id,
            on_model_selected=spec.on_model_selected,
            warning_confirm_label=(
                spec.warning_confirm_label.strip()
                or DEFAULT_MODEL_WARNING_CONFIRM_LABEL
            ),
            cancel_label=spec.cancel_label.strip()
            or DEFAULT_SLASH_CONFIRM_CANCEL_LABEL,
        )
        self._store_with_timeout(entry, timeout_seconds=timeout_seconds)
        await self._event_publisher.publish_prompt(prompt)
        return prompt

    async def open_choice_picker(self, spec: OpenChoicePickerInput) -> ActivePrompt:
        conversation_id = _validate_conversation_id(spec.conversation_id)
        choices = _build_choice_picker_options(spec.raw_choices)
        if not choices:
            msg = "choice picker requires at least one choice"
            raise InvalidPromptParamsError(msg)

        title, subtitle = split_choice_picker_title(spec.raw_title)
        if not title:
            msg = "choice picker title must not be empty"
            raise InvalidPromptParamsError(msg)

        timeout_seconds = _normalize_timeout(spec.timeout_seconds)
        await self._close_menu_prompts_for_conversation(
            conversation_id,
            reason=PromptCloseReason.CANCELLED,
        )

        prompt_id = validate_prompt_id(
            build_choice_picker_prompt_id(self._id_factory()),
        )
        prompt = ActivePrompt(
            prompt_id=prompt_id,
            conversation_id=conversation_id,
            kind=PromptKind.CHOICE_PICKER,
            timestamp_ms=self._now_ms(),
            choice_picker=ChoicePickerPrompt(
                title=title,
                subtitle=subtitle,
                choices=choices,
                allow_cancel=True,
                is_offer=spec.is_offer,
                timeout_seconds=timeout_seconds,
            ),
        )
        entry = _PendingPromptEntry(
            prompt=prompt,
            session_key=spec.session_key,
            hermes_id=None,
            chat_id=spec.chat_id,
            on_choice_selected=spec.on_choice_selected,
        )
        self._store_with_timeout(entry, timeout_seconds=timeout_seconds)
        await self._event_publisher.publish_prompt(prompt)
        return prompt

    async def open_slash_confirm(self, spec: OpenSlashConfirmInput) -> ActivePrompt:
        conversation_id = _validate_conversation_id(spec.conversation_id)
        confirm_id = spec.confirm_id.strip()
        if not confirm_id:
            msg = "confirm_id must not be empty"
            raise InvalidPromptParamsError(msg)

        title = activity.truncate_utf8_text(
            spec.title.strip() or DEFAULT_SLASH_CONFIRM_TITLE,
            max_bytes=MAX_PROMPT_TEXT_BYTES,
        )
        message = activity.truncate_utf8_text(
            strip_slash_confirm_text_fallback(spec.raw_message),
            max_bytes=MAX_PROMPT_TEXT_BYTES,
        )
        timeout_seconds = _normalize_timeout(spec.timeout_seconds)
        await self._close_menu_prompts_for_conversation(
            conversation_id,
            reason=PromptCloseReason.CANCELLED,
        )

        prompt_id = validate_prompt_id(build_slash_confirm_prompt_id(confirm_id))
        actions = (
            SlashConfirmAction(
                label=spec.approve_once_label.strip()
                or DEFAULT_SLASH_CONFIRM_APPROVE_ONCE_LABEL,
                choice=SlashConfirmDecision.ONCE,
                style=PromptActionStyle.PRIMARY,
            ),
            SlashConfirmAction(
                label=spec.always_approve_label.strip()
                or DEFAULT_SLASH_CONFIRM_ALWAYS_APPROVE_LABEL,
                choice=SlashConfirmDecision.ALWAYS,
                style=PromptActionStyle.SECONDARY,
            ),
            SlashConfirmAction(
                label=spec.cancel_label.strip() or DEFAULT_SLASH_CONFIRM_CANCEL_LABEL,
                choice=SlashConfirmDecision.CANCEL,
                style=PromptActionStyle.SECONDARY,
            ),
        )
        prompt = ActivePrompt(
            prompt_id=prompt_id,
            conversation_id=conversation_id,
            kind=PromptKind.SLASH_CONFIRM,
            timestamp_ms=self._now_ms(),
            slash_confirm=SlashConfirmPrompt(
                title=title,
                message=message,
                actions=actions,
                timeout_seconds=timeout_seconds,
            ),
        )
        entry = _PendingPromptEntry(
            prompt=prompt,
            session_key=spec.session_key,
            hermes_id=confirm_id,
        )
        self._store_with_timeout(entry, timeout_seconds=timeout_seconds)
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

        kind = entry.prompt.kind
        if kind is PromptKind.QUESTION:
            return await self._respond_to_question(entry, request)
        if kind is PromptKind.APPROVAL:
            return await self._respond_to_approval(entry, request)
        if kind is PromptKind.MODEL_PICKER:
            return await self._respond_to_model_picker(entry, request)
        if kind is PromptKind.CHOICE_PICKER:
            return await self._respond_to_choice_picker(entry, request)
        return await self._respond_to_slash_confirm(entry, request)

    async def close_prompt_by_hermes_id(
        self,
        *,
        kind: PromptKind,
        hermes_id: str,
        reason: PromptCloseReason,
    ) -> bool:
        prompt_id = _prompt_id_for_hermes_id(kind, hermes_id)
        entry = self._pop_entry(prompt_id)
        if entry is None:
            return False
        await self._publish_closed(entry.prompt, reason=reason)
        return True

    async def close_prompts_for_conversation(
        self,
        conversation_id: str,
        *,
        reason: PromptCloseReason,
        kinds: frozenset[PromptKind] | None = None,
    ) -> int:
        return await self._close_matching_prompts(
            conversation_id,
            reason=reason,
            predicate=lambda entry: kinds is None or entry.prompt.kind in kinds,
        )

    async def on_conversation_turn_started(self, conversation_id: str) -> int:
        return await self._close_matching_prompts(
            conversation_id,
            reason=PromptCloseReason.CANCELLED,
            predicate=_is_cancelled_on_new_turn,
        )

    async def on_conversation_turn_completed(self, conversation_id: str) -> int:
        closed = await self.close_prompts_for_conversation(
            conversation_id,
            reason=PromptCloseReason.CANCELLED,
            kinds=_TURN_BOUND_PROMPT_KINDS,
        )
        resolver = self._slash_confirm_resolver
        if resolver is None:
            return closed

        closed += await self._close_matching_prompts(
            conversation_id,
            reason=PromptCloseReason.CANCELLED,
            predicate=lambda entry: (
                entry.prompt.kind is PromptKind.SLASH_CONFIRM
                and entry.hermes_id is not None
                and entry.on_deferred_confirm is None
                and not resolver.is_slash_confirm_pending(
                    entry.session_key,
                    entry.hermes_id,
                )
            ),
        )
        return closed

    async def _close_matching_prompts(
        self,
        conversation_id: str,
        *,
        reason: PromptCloseReason,
        predicate: Callable[[_PendingPromptEntry], bool],
    ) -> int:
        matching_ids = [
            prompt_id
            for prompt_id, entry in self._active_prompts.items()
            if entry.prompt.conversation_id == conversation_id and predicate(entry)
        ]
        entries = [
            entry
            for prompt_id in matching_ids
            if (entry := self._pop_entry(prompt_id)) is not None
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
            self._pop_entry(prompt_id)

    def close(self) -> None:
        for prompt_id in list(self._active_prompts):
            self._pop_entry(prompt_id)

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
        self._pop_entry(entry.prompt.prompt_id)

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
        self._pop_entry(entry.prompt.prompt_id)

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

    async def _cancel_menu_prompt(
        self,
        entry: _PendingPromptEntry,
        request: RespondPromptRequest,
    ) -> RespondPromptResult:
        if (
            request.choice is not None
            or request.choices is not None
            or request.provider is not None
            or request.text is not None
            or request.skip
        ):
            msg = "cancel cannot be combined with other response fields"
            raise InvalidPromptParamsError(msg)
        self._pop_entry(entry.prompt.prompt_id)
        await self._publish_closed(entry.prompt, reason=PromptCloseReason.CANCELLED)
        return RespondPromptResult(
            prompt_id=entry.prompt.prompt_id,
            conversation_id=entry.prompt.conversation_id,
            accepted=True,
            reason=PromptCloseReason.CANCELLED,
        )

    async def _respond_to_model_picker(
        self,
        entry: _PendingPromptEntry,
        request: RespondPromptRequest,
    ) -> RespondPromptResult:
        picker = entry.prompt.model_picker
        on_selected = entry.on_model_selected
        if picker is None or on_selected is None:
            msg = "model picker prompt state is incomplete"
            raise PromptConflictError(msg)

        if request.cancel:
            return await self._cancel_menu_prompt(entry, request)

        provider_slug, model_id = _resolve_model_picker_selection(picker, request)
        self._pop_entry(entry.prompt.prompt_id)

        warning = (
            await self._model_selection_guard.check_model_selection(
                model_id,
                provider=provider_slug,
            )
            if self._model_selection_guard is not None
            else None
        )
        if warning is not None:
            await self._publish_closed(entry.prompt, reason=PromptCloseReason.ANSWERED)
            await self._open_model_guard_confirm(
                entry,
                warning=warning,
                on_confirm=lambda: on_selected(entry.chat_id, model_id, provider_slug),
            )
            return RespondPromptResult(
                prompt_id=entry.prompt.prompt_id,
                conversation_id=entry.prompt.conversation_id,
                accepted=True,
                reason=PromptCloseReason.ANSWERED,
            )

        reply_text = await self._invoke_menu_callback(
            entry.prompt,
            lambda: on_selected(entry.chat_id, model_id, provider_slug),
        )
        await self._publish_closed(entry.prompt, reason=PromptCloseReason.ANSWERED)
        await self._publish_reply_text(entry.prompt.conversation_id, reply_text)
        return RespondPromptResult(
            prompt_id=entry.prompt.prompt_id,
            conversation_id=entry.prompt.conversation_id,
            accepted=True,
            reason=PromptCloseReason.ANSWERED,
        )

    async def _respond_to_choice_picker(
        self,
        entry: _PendingPromptEntry,
        request: RespondPromptRequest,
    ) -> RespondPromptResult:
        picker = entry.prompt.choice_picker
        on_selected = entry.on_choice_selected
        if picker is None or on_selected is None:
            msg = "choice picker prompt state is incomplete"
            raise PromptConflictError(msg)

        if request.cancel:
            return await self._cancel_menu_prompt(entry, request)

        selected_value = _resolve_choice_picker_selection(picker, request)
        self._pop_entry(entry.prompt.prompt_id)
        reply_text = await self._invoke_menu_callback(
            entry.prompt,
            lambda: on_selected(entry.chat_id, selected_value),
        )
        await self._publish_closed(entry.prompt, reason=PromptCloseReason.ANSWERED)
        await self._publish_reply_text(entry.prompt.conversation_id, reply_text)
        return RespondPromptResult(
            prompt_id=entry.prompt.prompt_id,
            conversation_id=entry.prompt.conversation_id,
            accepted=True,
            reason=PromptCloseReason.ANSWERED,
        )

    async def _respond_to_deferred_confirm(
        self,
        entry: _PendingPromptEntry,
        decision: SlashConfirmDecision,
        on_confirm: Callable[[], Awaitable[str | None]],
    ) -> RespondPromptResult:
        if decision is SlashConfirmDecision.CANCEL:
            await self._publish_closed(
                entry.prompt,
                reason=PromptCloseReason.CANCELLED,
            )
            return RespondPromptResult(
                prompt_id=entry.prompt.prompt_id,
                conversation_id=entry.prompt.conversation_id,
                accepted=True,
                reason=PromptCloseReason.CANCELLED,
            )
        reply_text = await self._invoke_menu_callback(entry.prompt, on_confirm)
        await self._publish_closed(entry.prompt, reason=PromptCloseReason.ANSWERED)
        await self._publish_reply_text(entry.prompt.conversation_id, reply_text)
        return RespondPromptResult(
            prompt_id=entry.prompt.prompt_id,
            conversation_id=entry.prompt.conversation_id,
            accepted=True,
            reason=PromptCloseReason.ANSWERED,
        )

    async def _respond_to_slash_confirm(
        self,
        entry: _PendingPromptEntry,
        request: RespondPromptRequest,
    ) -> RespondPromptResult:
        confirm = entry.prompt.slash_confirm
        if confirm is None:
            msg = "slash confirm prompt state is incomplete"
            raise PromptConflictError(msg)

        decision = _resolve_slash_confirm_decision(confirm, request)
        self._pop_entry(entry.prompt.prompt_id)

        if entry.on_deferred_confirm is not None:
            return await self._respond_to_deferred_confirm(
                entry,
                decision,
                entry.on_deferred_confirm,
            )

        if self._slash_confirm_resolver is None or entry.hermes_id is None:
            await self._publish_closed(entry.prompt, reason=PromptCloseReason.CANCELLED)
            msg = "slash confirm resolver is unavailable"
            raise PromptConflictError(msg)

        resolution = await self._slash_confirm_resolver.resolve_slash_confirm(
            entry.session_key,
            entry.hermes_id,
            decision,
        )
        if not resolution.resolved:
            await self._publish_closed(entry.prompt, reason=PromptCloseReason.TIMED_OUT)
            msg = f"prompt {entry.prompt.prompt_id!r} is no longer pending"
            raise PromptConflictError(msg)

        close_reason = (
            PromptCloseReason.CANCELLED
            if decision is SlashConfirmDecision.CANCEL
            else PromptCloseReason.ANSWERED
        )
        await self._publish_closed(entry.prompt, reason=close_reason)
        await self._publish_reply_text(
            entry.prompt.conversation_id,
            resolution.reply_text,
        )
        return RespondPromptResult(
            prompt_id=entry.prompt.prompt_id,
            conversation_id=entry.prompt.conversation_id,
            accepted=True,
            reason=close_reason,
        )

    async def _open_model_guard_confirm(
        self,
        source_entry: _PendingPromptEntry,
        *,
        warning: ModelSelectionWarning,
        on_confirm: Callable[[], Awaitable[str | None]],
    ) -> ActivePrompt:
        timeout_seconds = DEFAULT_PICKER_TIMEOUT_SECONDS
        prompt_id = validate_prompt_id(
            build_slash_confirm_prompt_id(f"guard-{self._id_factory()}"),
        )
        prompt = ActivePrompt(
            prompt_id=prompt_id,
            conversation_id=source_entry.prompt.conversation_id,
            kind=PromptKind.SLASH_CONFIRM,
            timestamp_ms=self._now_ms(),
            slash_confirm=SlashConfirmPrompt(
                title=activity.truncate_utf8_text(
                    warning.title.strip() or DEFAULT_MODEL_GUARD_CONFIRM_TITLE,
                    max_bytes=MAX_PROMPT_TEXT_BYTES,
                ),
                message=activity.truncate_utf8_text(
                    warning.message.strip(),
                    max_bytes=MAX_PROMPT_TEXT_BYTES,
                ),
                actions=(
                    SlashConfirmAction(
                        label=source_entry.warning_confirm_label,
                        choice=SlashConfirmDecision.ONCE,
                        style=PromptActionStyle.DANGER,
                    ),
                    SlashConfirmAction(
                        label=source_entry.cancel_label,
                        choice=SlashConfirmDecision.CANCEL,
                        style=PromptActionStyle.SECONDARY,
                    ),
                ),
                timeout_seconds=timeout_seconds,
            ),
        )
        confirm_entry = _PendingPromptEntry(
            prompt=prompt,
            session_key=source_entry.session_key,
            hermes_id=None,
            on_deferred_confirm=on_confirm,
        )
        self._store_with_timeout(confirm_entry, timeout_seconds=timeout_seconds)
        await self._event_publisher.publish_prompt(prompt)
        return prompt

    async def _invoke_menu_callback(
        self,
        prompt: ActivePrompt,
        callback: Callable[[], Awaitable[str | None]],
    ) -> str | None:
        try:
            return await callback()
        except Exception as exc:
            await self._publish_closed(prompt, reason=PromptCloseReason.CANCELLED)
            msg = f"failed to apply prompt selection: {exc}"
            raise PromptConflictError(msg) from exc

    async def _publish_reply_text(
        self,
        conversation_id: str,
        reply_text: str | None,
    ) -> None:
        if reply_text is None or not reply_text.strip():
            return
        if self._reply_publisher is None:
            return
        await self._reply_publisher.publish_reply(conversation_id, reply_text)

    async def _close_menu_prompts_for_conversation(
        self,
        conversation_id: str,
        *,
        reason: PromptCloseReason,
    ) -> int:
        return await self.close_prompts_for_conversation(
            conversation_id,
            reason=reason,
            kinds=_MENU_PROMPT_KINDS,
        )

    def _store_with_timeout(
        self,
        entry: _PendingPromptEntry,
        *,
        timeout_seconds: int | None,
    ) -> None:
        prompt_id = entry.prompt.prompt_id
        self._pop_entry(prompt_id)
        if timeout_seconds is not None and self._timer_scheduler is not None:
            entry.timeout_handle = self._timer_scheduler.schedule_later(
                float(timeout_seconds),
                lambda: self._expire_prompt(prompt_id),
            )
        self._active_prompts[prompt_id] = entry

    async def _expire_prompt(self, prompt_id: str) -> None:
        entry = self._pop_entry(prompt_id)
        if entry is None:
            return
        if (
            entry.prompt.kind is PromptKind.SLASH_CONFIRM
            and entry.hermes_id is not None
            and entry.on_deferred_confirm is None
            and self._slash_confirm_resolver is not None
        ):
            self._slash_confirm_resolver.clear_slash_confirm(
                entry.session_key,
                confirm_id=entry.hermes_id,
            )
        await self._publish_closed(entry.prompt, reason=PromptCloseReason.TIMED_OUT)

    def _pop_entry(self, prompt_id: str) -> _PendingPromptEntry | None:
        entry = self._active_prompts.pop(prompt_id, None)
        if entry is not None and entry.timeout_handle is not None:
            entry.timeout_handle.cancel()
            entry.timeout_handle = None
        return entry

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
    if request.provider is not None:
        msg = "provider is not supported for question prompts"
        raise InvalidPromptParamsError(msg)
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
        or request.provider is not None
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


def _normalize_timeout(raw_timeout: int | None) -> int | None:
    if raw_timeout is None or raw_timeout <= 0:
        return None
    return raw_timeout


def _is_cancelled_on_new_turn(entry: _PendingPromptEntry) -> bool:
    if entry.prompt.kind in {PromptKind.MODEL_PICKER, PromptKind.CHOICE_PICKER}:
        return True
    return (
        entry.prompt.kind is PromptKind.SLASH_CONFIRM
        and entry.on_deferred_confirm is not None
    )


def _build_model_picker_providers(
    raw_providers: Sequence[RawModelPickerProvider],
    *,
    current_model: str | None,
    current_provider: str | None,
) -> tuple[ModelPickerProvider, ...]:
    current_provider_folded = (
        current_provider.casefold() if current_provider is not None else None
    )
    seen_slugs: set[str] = set()
    providers: list[ModelPickerProvider] = []
    for raw in raw_providers:
        slug = raw.slug.strip()
        if not slug:
            continue
        slug_key = slug.casefold()
        if slug_key in seen_slugs:
            continue
        seen_slugs.add(slug_key)
        is_current_provider = raw.is_current or (
            current_provider_folded is not None and slug_key == current_provider_folded
        )
        models = _build_model_picker_models(
            raw.models,
            current_model=current_model if is_current_provider else None,
        )
        total_models = (
            raw.total_models
            if raw.total_models is not None and raw.total_models >= len(models)
            else len(models)
        )
        providers.append(
            ModelPickerProvider(
                slug=slug,
                name=raw.name.strip() or slug,
                is_current=is_current_provider,
                total_models=total_models,
                plan_line=text.normalize_optional_text(raw.plan_line),
                models=models,
            ),
        )
    return tuple(providers)


def _build_model_picker_models(
    raw_models: Sequence[RawModelPickerModel],
    *,
    current_model: str | None,
) -> tuple[ModelPickerModel, ...]:
    seen_ids: set[str] = set()
    models: list[ModelPickerModel] = []
    for raw in raw_models:
        model_id = raw.model_id.strip()
        if not model_id or model_id in seen_ids:
            continue
        seen_ids.add(model_id)
        models.append(
            ModelPickerModel(
                model_id=model_id,
                label=raw.label.strip() or model_id,
                is_current=current_model is not None and model_id == current_model,
                usage_badge=text.normalize_optional_text(raw.usage_badge),
            ),
        )
    return tuple(models)


def _resolve_current_provider_name(
    raw_name: str | None,
    *,
    current_provider: str | None,
    providers: Sequence[ModelPickerProvider],
) -> str | None:
    cleaned = text.normalize_optional_text(raw_name)
    if cleaned is not None:
        return cleaned
    for provider in providers:
        if provider.is_current:
            return provider.name
    return current_provider


def _build_choice_picker_options(
    raw_choices: Sequence[RawChoicePickerOption],
) -> tuple[ChoicePickerOption, ...]:
    seen_values: set[str] = set()
    options: list[ChoicePickerOption] = []
    for raw in raw_choices:
        value = raw.value.strip()
        if not value or value in seen_values:
            continue
        seen_values.add(value)
        label = activity.truncate_utf8_text(
            raw.label.strip() or value,
            max_bytes=MAX_PROMPT_TEXT_BYTES,
        )
        options.append(
            ChoicePickerOption(
                value=value,
                label=label,
                is_current=raw.is_current,
            ),
        )
    return tuple(options)


def _resolve_model_picker_selection(
    picker: ModelPickerPrompt,
    request: RespondPromptRequest,
) -> tuple[str, str]:
    if request.skip or request.choices is not None or request.text is not None:
        msg = "model picker prompts require provider and choice, or cancel"
        raise InvalidPromptParamsError(msg)
    if request.provider is None or request.choice is None:
        msg = "model picker prompts require both provider and choice"
        raise InvalidPromptParamsError(msg)

    raw_provider = request.provider.strip()
    raw_model = request.choice.strip()
    if not raw_provider or not raw_model:
        msg = "provider and choice must not be empty"
        raise InvalidPromptParamsError(msg)

    matched_provider = _match_exact_or_casefold(
        picker.providers,
        raw_provider,
        key=lambda provider: provider.slug,
    )
    if matched_provider is None:
        msg = f"provider {request.provider!r} was not offered for this prompt"
        raise InvalidPromptParamsError(msg)

    if not matched_provider.models:
        return (matched_provider.slug, raw_model)

    matched_model = _match_exact_or_casefold(
        matched_provider.models,
        raw_model,
        key=lambda model: model.model_id,
    )
    if matched_model is None:
        msg = (
            f"model {request.choice!r} was not offered under provider "
            f"{matched_provider.slug!r}"
        )
        raise InvalidPromptParamsError(msg)
    return (matched_provider.slug, matched_model.model_id)


_MatchItemT = TypeVar("_MatchItemT")


def _match_exact_or_casefold(
    items: Sequence[_MatchItemT],
    target: str,
    *,
    key: Callable[[_MatchItemT], str],
) -> _MatchItemT | None:
    for item in items:
        if key(item) == target:
            return item
    folded = target.casefold()
    for item in items:
        if key(item).casefold() == folded:
            return item
    return None


def _resolve_choice_picker_selection(
    picker: ChoicePickerPrompt,
    request: RespondPromptRequest,
) -> str:
    if (
        request.skip
        or request.choices is not None
        or request.provider is not None
        or request.text is not None
    ):
        msg = "choice picker prompts accept a single choice or cancel"
        raise InvalidPromptParamsError(msg)
    if request.choice is None:
        msg = "choice picker prompts require choice or cancel"
        raise InvalidPromptParamsError(msg)

    stripped = request.choice.strip()
    if not stripped:
        msg = "choice must not be empty"
        raise InvalidPromptParamsError(msg)
    matched = _match_exact_or_casefold(
        picker.choices,
        stripped,
        key=lambda option: option.value,
    )
    if matched is None:
        msg = f"choice {request.choice!r} was not offered for this prompt"
        raise InvalidPromptParamsError(msg)
    return matched.value


def _parse_slash_confirm_decision(
    request: RespondPromptRequest,
) -> SlashConfirmDecision:
    if request.cancel:
        if request.choice is not None:
            msg = "cancel cannot be combined with choice"
            raise InvalidPromptParamsError(msg)
        return SlashConfirmDecision.CANCEL
    if request.choice is None:
        msg = "slash confirm prompts require choice or cancel"
        raise InvalidPromptParamsError(msg)
    normalized = request.choice.strip().casefold()
    try:
        return SlashConfirmDecision(normalized)
    except ValueError as exc:
        msg = f"unsupported slash confirm choice: {request.choice!r}"
        raise InvalidPromptParamsError(msg) from exc


def _resolve_slash_confirm_decision(
    confirm: SlashConfirmPrompt,
    request: RespondPromptRequest,
) -> SlashConfirmDecision:
    if (
        request.skip
        or request.choices is not None
        or request.provider is not None
        or request.text is not None
    ):
        msg = "slash confirm prompts only accept a single offered choice or cancel"
        raise InvalidPromptParamsError(msg)
    decision = _parse_slash_confirm_decision(request)
    offered_decisions = {action.choice for action in confirm.actions}
    if decision not in offered_decisions:
        msg = f"slash confirm choice {decision.value!r} was not offered for this prompt"
        raise InvalidPromptParamsError(msg)
    return decision


def _prompt_id_for_hermes_id(kind: PromptKind, hermes_id: str) -> str:
    if kind is PromptKind.QUESTION:
        return build_clarify_prompt_id(hermes_id)
    if kind is PromptKind.SLASH_CONFIRM:
        return build_slash_confirm_prompt_id(hermes_id)
    return build_approval_prompt_id(hermes_id)
