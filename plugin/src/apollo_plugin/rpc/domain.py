from __future__ import annotations

import dataclasses
import enum
import unicodedata
from collections.abc import Awaitable, Callable
from typing import TYPE_CHECKING, Protocol, TypeAlias, TypeVar

if TYPE_CHECKING:
    from collections.abc import Mapping

    from apollo_plugin.android_control import domain as android_domain
    from apollo_plugin.chat import attachments as media
    from apollo_plugin.chat import search, talk
    from apollo_plugin.live import call_context as live_context
    from apollo_plugin.live import domain as live_domain
    from apollo_plugin.screen import domain as screen_domain
    from apollo_plugin.shared import device_platform

_HandlerT = TypeVar("_HandlerT")
_RequestT = TypeVar("_RequestT")
_ResponseT = TypeVar("_ResponseT")

PROTOCOL_VERSION = 1
MAX_DEVICE_NAME_LENGTH = 128

EVENT_TURN = "turn"
EVENT_MESSAGE = "message"
EVENT_PENDING_MESSAGE = "pending_message"
EVENT_SPOKEN_LINES = "spoken_lines"
EVENT_DELTA = "delta"
EVENT_STEP = "step"
EVENT_STEP_DELTA = "step_delta"
EVENT_ACTIVITY = "activity"
EVENT_CONVERSATION = "conversation"
EVENT_CONVERSATION_READ = "conversation_read"
EVENT_INBOX = "inbox"
EVENT_NOTICE_SEEN = "notice_seen"
EVENT_PROMPT = "prompt"
EVENT_PROMPT_CLOSED = "prompt_closed"
EVENT_SCREEN_REQUEST = "screen_request"
EVENT_ANDROID_ACTION = "android_action"
EVENT_SYNCED = "synced"


class MessageRole(enum.StrEnum):
    USER = "user"
    ASSISTANT = "assistant"


class StepKind(enum.StrEnum):
    THOUGHT = "thought"
    TOOL = "tool"
    STATUS = "status"


class StepStatus(enum.StrEnum):
    RUNNING = "running"
    COMPLETED = "completed"
    FAILED = "failed"


class PromptKind(enum.StrEnum):
    QUESTION = "question"
    APPROVAL = "approval"
    MODEL_PICKER = "model_picker"
    CHOICE_PICKER = "choice_picker"
    SLASH_CONFIRM = "slash_confirm"


class PromptActionStyle(enum.StrEnum):
    PRIMARY = "primary"
    SECONDARY = "secondary"
    DANGER = "danger"


@dataclasses.dataclass(frozen=True)
class HelloRequest:
    protocol_version: int


@dataclasses.dataclass(frozen=True)
class PairRequest:
    device_name: str


@dataclasses.dataclass(frozen=True)
class PairResponse:
    device_id: str
    device_secret: str
    preview_key: str


@dataclasses.dataclass(frozen=True)
class BeginPushRequest:
    fid: str = dataclasses.field(repr=False)
    request_id: str = dataclasses.field(repr=False)


@dataclasses.dataclass(frozen=True)
class BeginPushResponse:
    authorized: bool


@dataclasses.dataclass(frozen=True)
class ConfirmPushRequest(BeginPushRequest):
    challenge: str = dataclasses.field(repr=False)


@dataclasses.dataclass(frozen=True)
class ClearPushRequest:
    pass


@dataclasses.dataclass(frozen=True)
class AckRequest:
    event_id: str
    is_seen: bool = True


@dataclasses.dataclass(frozen=True)
class SendRequest:
    conversation_id: str
    client_message_id: str
    text: str
    inbox_card_id: int | None = None
    attachments: tuple[media.Upload, ...] = ()
    screen_platform: device_platform.DevicePlatform | None = None
    can_control_android: bool = False
    from_live: bool = False
    was_typed: bool = False
    call_context: tuple[live_context.SpokenTurn, ...] = ()
    spoken_lines: tuple[talk.SpokenLine, ...] = ()


@dataclasses.dataclass(frozen=True)
class SendResponse:
    deduplicated: bool
    attachments: tuple[media.Attachment, ...] = ()
    pending: bool = False


@dataclasses.dataclass(frozen=True)
class AddSpokenLinesRequest:
    conversation_id: str
    lines: tuple[talk.SpokenLine, ...]
    client_message_id: str | None = None


@dataclasses.dataclass(frozen=True)
class AddSpokenLinesResponse:
    message_id: int | None


@dataclasses.dataclass(frozen=True)
class CancelQueuedRequest:
    conversation_id: str
    client_message_id: str


@dataclasses.dataclass(frozen=True)
class CancelQueuedResponse:
    cancelled: bool


@dataclasses.dataclass(frozen=True)
class GetAttachmentRequest:
    id: str
    offset: int = 0


@dataclasses.dataclass(frozen=True)
class GetAttachmentResponse:
    data: bytes = dataclasses.field(repr=False)
    file_sha256: str | None = None


@dataclasses.dataclass(frozen=True)
class StagedFile:
    size_bytes: int
    sha256: str


@dataclasses.dataclass(frozen=True)
class StopRequest:
    conversation_id: str


@dataclasses.dataclass(frozen=True)
class StopResponse:
    stopped: bool


@dataclasses.dataclass(frozen=True)
class ConversationSummary:
    conversation_id: str
    title: str | None
    latest_message_id: int
    updated_at_ms: int
    latest_message_preview: str = dataclasses.field(repr=False)
    last_read_message_id: int | None = None
    emoji: str | None = None


@dataclasses.dataclass(frozen=True)
class SyncRequest:
    inbox_revision: int
    conversation_cursor: str | None = None
    known_prompt_ids: tuple[str, ...] = ()
    continuation: int | None = None


@dataclasses.dataclass(frozen=True)
class PromptChoice:
    label: str
    recommended: bool = False


@dataclasses.dataclass(frozen=True)
class QuestionPrompt:
    question: str
    choices: tuple[PromptChoice, ...] = ()
    multi_select: bool = False


@dataclasses.dataclass(frozen=True)
class ApprovalAction:
    label: str
    choice: str
    style: PromptActionStyle


@dataclasses.dataclass(frozen=True)
class ApprovalPrompt:
    command: str
    reason: str | None = None
    actions: tuple[ApprovalAction, ...] = ()
    timeout_seconds: int | None = None


@dataclasses.dataclass(frozen=True)
class ModelPickerModel:
    model_id: str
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
    current_provider_name: str | None = None
    providers: tuple[ModelPickerProvider, ...] = ()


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
    is_offer: bool = False


@dataclasses.dataclass(frozen=True)
class SlashConfirmAction:
    label: str
    choice: str
    style: PromptActionStyle


@dataclasses.dataclass(frozen=True)
class SlashConfirmPrompt:
    title: str
    message: str
    actions: tuple[SlashConfirmAction, ...] = ()


@dataclasses.dataclass(frozen=True)
class PendingPrompt:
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
class InboxCard:
    card_id: int
    title: str | None
    content: str
    created_at_ms: int
    is_read: bool
    conversation_id: str | None


@dataclasses.dataclass(frozen=True)
class SyncResponse:
    conversation_cursor: str
    inbox_revision: int
    reset_conversations: bool
    continuation: int | None = None
    deleted_conversation_ids: tuple[str, ...] = ()
    closed_prompt_ids: tuple[str, ...] = ()
    inbox_prefix: str | None = dataclasses.field(default=None, repr=False)
    conversations: tuple[ConversationSummary, ...] = ()
    prompts: tuple[PendingPrompt, ...] = ()
    inbox: tuple[InboxCard, ...] = ()


@dataclasses.dataclass(frozen=True)
class ReadInboxRequest:
    through_id: int


@dataclasses.dataclass(frozen=True)
class ReadConversationRequest:
    conversation_id: str
    through_id: int


@dataclasses.dataclass(frozen=True)
class RespondRequest:
    prompt_id: str
    conversation_id: str
    choice: str | None = None
    choices: tuple[str, ...] | None = None
    provider: str | None = None
    text: str | None = None
    skip: bool = False
    cancel: bool = False


@dataclasses.dataclass(frozen=True)
class SlashCommand:
    name: str
    description: str
    aliases: tuple[str, ...] = ()
    args_hint: str | None = None
    subcommands: tuple[str, ...] = ()


@dataclasses.dataclass(frozen=True)
class CommandsRequest:
    pass


@dataclasses.dataclass(frozen=True)
class CommandsResponse:
    commands: tuple[SlashCommand, ...]


@dataclasses.dataclass(frozen=True)
class ShareScreenRequest:
    request_id: str
    answer: screen_domain.Answer


@dataclasses.dataclass(frozen=True)
class ReportAndroidActionRequest:
    request_id: str
    report: android_domain.Report


@dataclasses.dataclass(frozen=True)
class StartLiveRequest:
    offer_sdp: str = dataclasses.field(repr=False)
    language: str
    agent_name: str
    voice: str | None = None
    time_zone: str | None = None
    conversation_id: str | None = None


@dataclasses.dataclass(frozen=True)
class StartLiveResponse:
    answer_sdp: str = dataclasses.field(repr=False)


@dataclasses.dataclass(frozen=True)
class StartPilotRequest:
    offer_sdp: str = dataclasses.field(repr=False)
    platform: device_platform.DevicePlatform
    width: int
    height: int
    language: str
    agent_name: str
    time_zone: str | None = None
    conversation_id: str | None = None


@dataclasses.dataclass(frozen=True)
class StartPilotResponse:
    answer_sdp: str = dataclasses.field(repr=False)


@dataclasses.dataclass(frozen=True)
class LiveStatusRequest:
    pass


@dataclasses.dataclass(frozen=True)
class LiveStatusResponse:
    is_signed_in: bool | None
    voices: tuple[str, ...]
    default_voice: str


@dataclasses.dataclass(frozen=True)
class CheckTellingRequest:
    telling: live_domain.Telling


@dataclasses.dataclass(frozen=True)
class CheckTellingResponse:
    is_told: bool


@dataclasses.dataclass(frozen=True)
class RenameRequest:
    conversation_id: str
    title: str


@dataclasses.dataclass(frozen=True)
class RenameResponse:
    title: str


@dataclasses.dataclass(frozen=True)
class DeleteRequest:
    conversation_id: str


@dataclasses.dataclass(frozen=True)
class ActivityStep:
    step_id: str
    kind: StepKind
    status: StepStatus
    duration_ms: int | None = None
    text: str | None = None
    tool_name: str | None = None
    arguments: str | None = None
    result: str | None = None
    error: str | None = None


@dataclasses.dataclass(frozen=True)
class HistoryMessage:
    message_id: int
    role: MessageRole
    content: str
    timestamp_ms: int
    client_message_id: str | None = None
    steps: tuple[ActivityStep, ...] = ()
    attachments: tuple[media.Attachment, ...] = ()
    merged_client_message_ids: tuple[str, ...] = ()
    steering_lines: tuple[int, ...] = ()
    spoken_lines: tuple[talk.SpokenLine, ...] = ()
    is_unfinished: bool = False


@dataclasses.dataclass(frozen=True)
class HistoryRequest:
    conversation_id: str
    limit: int
    after_id: int | None = None
    before_id: int | None = None
    fingerprint: str | None = None


@dataclasses.dataclass(frozen=True)
class HistoryResponse:
    messages: tuple[HistoryMessage, ...]
    has_more: bool
    unchanged: bool


@dataclasses.dataclass(frozen=True)
class SearchRequest:
    query: str
    before_id: int | None = None


@dataclasses.dataclass(frozen=True)
class SearchResponse:
    matches: tuple[search.ConversationMatch, ...]
    has_more: bool = False


@dataclasses.dataclass(frozen=True)
class AuthenticatedDevice:
    device_id: str
    device_name: str
    pairing_id: bytes = dataclasses.field(repr=False)


@dataclasses.dataclass(frozen=True)
class RpcSessionContext:
    authenticated_device: AuthenticatedDevice | None = None
    pair: Handler[PairRequest, PairResponse] | None = None


class RpcDomainError(Exception):
    def __init__(self, details: str) -> None:
        super().__init__(details)
        self.details = details


class UnsupportedProtocolVersionError(RpcDomainError):
    def __init__(self, requested_version: int) -> None:
        super().__init__(
            f"Requested protocol version {requested_version}. "
            f"This plugin supports version {PROTOCOL_VERSION}."
        )


class PairingUnavailableError(RpcDomainError):
    def __init__(
        self,
        details: str = "pairing is not active on this gateway",
    ) -> None:
        super().__init__(details)


class UnauthorizedError(RpcDomainError):
    def __init__(
        self,
        details: str = "paired device authentication is required for this call",
    ) -> None:
        super().__init__(details)


class GatewayUnavailableError(RpcDomainError):
    pass


class NotFoundError(RpcDomainError):
    pass


class ConflictError(RpcDomainError):
    pass


class LiveNotSignedInError(RpcDomainError):
    def __init__(self) -> None:
        super().__init__("Hermes is not signed in to ChatGPT")


class LiveUsedUpError(RpcDomainError):
    def __init__(self, *, resets_at_ms: int) -> None:
        super().__init__("the voice allowance is used up")
        self.resets_at_ms = resets_at_ms


class LiveRefusedError(RpcDomainError):
    def __init__(self, provider_message: str) -> None:
        super().__init__("the voice provider refused the call")
        self.provider_message = provider_message


class LiveUnavailableError(RpcDomainError):
    def __init__(self) -> None:
        super().__init__("Live is not available on this Hermes")


class LiveTooSlowError(RpcDomainError):
    def __init__(self) -> None:
        super().__init__("ChatGPT took too long")


class InvalidParamsError(RpcDomainError):
    pass


Handler: TypeAlias = Callable[[_RequestT], Awaitable[_ResponseT]]
SessionHandler: TypeAlias = Callable[["EventSender", _RequestT], Awaitable[None]]


class EncryptedMessageChannel(Protocol):
    async def send_message(self, payload: bytes) -> None: ...

    async def recv_message(self) -> bytes | None: ...

    async def close(self) -> None: ...


@dataclasses.dataclass(frozen=True)
class ActivePairingChallenge:
    challenge_id: str
    psk: bytes
    pair: Handler[PairRequest, PairResponse]


class PairingChallengeProvider(Protocol):
    def active_challenge(self) -> ActivePairingChallenge | None: ...


class EventSender(Protocol):
    async def send_event(
        self,
        method: str,
        params: Mapping[str, object],
    ) -> None: ...


@dataclasses.dataclass(frozen=True)
class SessionVisibility:
    conversation_ids: frozenset[str] = frozenset()
    previews: frozenset[str] = frozenset()
    screen_conversation_id: str | None = None
    can_control_android: bool = False
    telling_conversation_id: str | None = None

    @property
    def controlled_conversation_id(self) -> str | None:
        return self.screen_conversation_id if self.can_control_android else None


class RequestObserver(Protocol):
    def withdraw(self, session: EventSender) -> None: ...

    def disconnect(self, session: EventSender) -> None: ...


class SessionEventObserver(Protocol):
    async def register(self, sender: EventSender) -> None: ...

    async def set_visibility(
        self, sender: EventSender, visibility: SessionVisibility
    ) -> None: ...

    def unregister(self, sender: EventSender) -> None: ...


class RpcSessionServer(Protocol):
    async def serve(self) -> None: ...


@dataclasses.dataclass(frozen=True)
class RpcHandlers:
    pair: Handler[PairRequest, PairResponse] | None = None
    send: Handler[SendRequest, SendResponse] | None = None
    get_attachment: Handler[GetAttachmentRequest, GetAttachmentResponse] | None = None
    stop: Handler[StopRequest, StopResponse] | None = None
    cancel_queued: Handler[CancelQueuedRequest, CancelQueuedResponse] | None = None
    add_spoken_lines: Handler[AddSpokenLinesRequest, AddSpokenLinesResponse] | None = (
        None
    )
    sync: Handler[SyncRequest, SyncResponse] | None = None
    rename: Handler[RenameRequest, RenameResponse] | None = None
    delete: Handler[DeleteRequest, None] | None = None
    history: Handler[HistoryRequest, HistoryResponse] | None = None
    search: Handler[SearchRequest, SearchResponse] | None = None
    respond: Handler[RespondRequest, None] | None = None
    commands: Handler[CommandsRequest, CommandsResponse] | None = None
    read_inbox: Handler[ReadInboxRequest, None] | None = None
    read_conversation: Handler[ReadConversationRequest, None] | None = None
    begin_push: Handler[BeginPushRequest, BeginPushResponse] | None = None
    confirm_push: Handler[ConfirmPushRequest, None] | None = None
    clear_push: Handler[ClearPushRequest, None] | None = None
    ack: Handler[AckRequest, None] | None = None
    share_screen: SessionHandler[ShareScreenRequest] | None = None
    report_android_action: SessionHandler[ReportAndroidActionRequest] | None = None
    start_live: Handler[StartLiveRequest, StartLiveResponse] | None = None
    start_pilot: Handler[StartPilotRequest, StartPilotResponse] | None = None
    live_status: Handler[LiveStatusRequest, LiveStatusResponse] | None = None
    check_telling: Handler[CheckTellingRequest, CheckTellingResponse] | None = None


def require_supported_version(request: HelloRequest) -> None:
    if request.protocol_version != PROTOCOL_VERSION:
        raise UnsupportedProtocolVersionError(request.protocol_version)


async def pair_device(
    pair: Handler[PairRequest, PairResponse] | None, request: PairRequest
) -> PairResponse:
    device_name = _normalize_device_name(request.device_name)
    if pair is None:
        raise PairingUnavailableError
    return await pair(PairRequest(device_name=device_name))


def paired(handler: _HandlerT | None) -> _HandlerT:
    if handler is None:
        raise UnauthorizedError
    return handler


def _normalize_device_name(raw_name: str) -> str:
    trimmed = raw_name.strip()
    if not trimmed:
        msg = "device_name must not be empty"
        raise InvalidParamsError(msg)
    if len(trimmed) > MAX_DEVICE_NAME_LENGTH:
        msg = f"device_name must be at most {MAX_DEVICE_NAME_LENGTH} characters"
        raise InvalidParamsError(msg)
    if any(unicodedata.category(ch) == "Cc" for ch in trimmed):
        msg = "device_name must not contain control characters"
        raise InvalidParamsError(msg)
    return trimmed
