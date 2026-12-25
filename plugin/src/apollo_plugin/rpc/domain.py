from __future__ import annotations

import dataclasses
import enum
import unicodedata
from typing import TYPE_CHECKING, Protocol

if TYPE_CHECKING:
    from collections.abc import Mapping

    from apollo_plugin.chat import attachments as media
    from apollo_plugin.chat import search, talk
    from apollo_plugin.live import call_context as live_context
    from apollo_plugin.live import domain as live_domain
    from apollo_plugin.phone import domain as phone_domain
    from apollo_plugin.screen import domain as screen_domain

PROTOCOL_VERSION = 4
MAX_DEVICE_NAME_LENGTH = 128

METHOD_HELLO = "hello"
METHOD_VISIBILITY = "visibility"
METHOD_PAIR = "pair"
METHOD_BEGIN_PUSH = "begin_push"
METHOD_CONFIRM_PUSH = "confirm_push"
METHOD_CLEAR_PUSH = "clear_push"
METHOD_ACK = "ack"
METHOD_SEND = "send"
METHOD_UPLOAD_OFFSET = "upload_offset"
METHOD_UPLOAD_CHUNK = "upload_chunk"
METHOD_GET_ATTACHMENT = "get_attachment"
METHOD_STOP = "stop"
METHOD_CANCEL_QUEUED = "cancel_queued"
METHOD_ADD_SPOKEN_LINES = "add_spoken_lines"
METHOD_SYNC = "sync"
METHOD_READ_INBOX = "read_inbox"
METHOD_READ_CONVERSATION = "read_conversation"
METHOD_RENAME = "rename"
METHOD_DELETE = "delete"
METHOD_HISTORY = "history"
METHOD_SEARCH = "search"
METHOD_RESPOND = "respond"
METHOD_COMMANDS = "commands"
METHOD_SHARE_SCREEN = "share_screen"
METHOD_REPORT_PHONE_ACTION = "report_phone_action"
METHOD_START_LIVE = "start_live"
METHOD_LOOK_AT_SCREEN = "look_at_screen"
METHOD_LIVE_STATUS = "live_status"
METHOD_CHECK_TELLING = "check_telling"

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
EVENT_PROMPT = "prompt"
EVENT_PROMPT_CLOSED = "prompt_closed"
EVENT_SCREEN_REQUEST = "screen_request"
EVENT_PHONE_ACTION = "phone_action"
EVENT_SYNCED = "synced"


class ConversationTitleSource(enum.StrEnum):
    DERIVED = "derived"
    LLM = "llm"
    USER = "user"


class MessageRole(enum.StrEnum):
    USER = "user"
    ASSISTANT = "assistant"


class StepKind(enum.StrEnum):
    THOUGHT = "thought"
    TOOL = "tool"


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


class PromptCloseReason(enum.StrEnum):
    ANSWERED = "answered"
    SKIPPED = "skipped"
    TIMED_OUT = "timed_out"
    CANCELLED = "cancelled"


@dataclasses.dataclass(frozen=True)
class HelloRequest:
    protocol_version: int


@dataclasses.dataclass(frozen=True)
class HelloResponse:
    protocol_version: int
    plugin_version: str
    can_start_live: bool = False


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
class ConfirmPushResponse:
    pass


@dataclasses.dataclass(frozen=True)
class ClearPushRequest:
    pass


@dataclasses.dataclass(frozen=True)
class ClearPushResponse:
    pass


@dataclasses.dataclass(frozen=True)
class AckRequest:
    event_id: str
    is_seen: bool = True


@dataclasses.dataclass(frozen=True)
class AckResponse:
    ok: bool


@dataclasses.dataclass(frozen=True)
class SendRequest:
    conversation_id: str
    client_message_id: str
    text: str
    inbox_card_id: int | None = None
    attachments: tuple[media.Upload, ...] = ()
    can_show_screen: bool = False
    can_control_phone: bool = False
    from_live: bool = False
    call_context: tuple[live_context.SpokenTurn, ...] = ()
    spoken_lines: tuple[talk.SpokenLine, ...] = ()


@dataclasses.dataclass(frozen=True)
class SendResponse:
    conversation_id: str
    client_message_id: str
    deduplicated: bool
    attachments: tuple[media.Attachment, ...] = ()
    pending: bool = False


@dataclasses.dataclass(frozen=True)
class AddSpokenLinesRequest:
    conversation_id: str
    lines: tuple[talk.SpokenLine, ...]


@dataclasses.dataclass(frozen=True)
class AddSpokenLinesResponse:
    added: bool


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
    conversation_id: str
    stopped: bool


@dataclasses.dataclass(frozen=True)
class ConversationSummary:
    conversation_id: str
    title: str | None
    title_source: ConversationTitleSource | None
    latest_message_id: int | None
    created_at_ms: int
    updated_at_ms: int
    latest_message_preview: str | None = dataclasses.field(repr=False)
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
    allow_free_text: bool = True
    allow_skip: bool = True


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
    choice: str
    style: PromptActionStyle


@dataclasses.dataclass(frozen=True)
class SlashConfirmPrompt:
    title: str
    message: str
    actions: tuple[SlashConfirmAction, ...] = ()
    timeout_seconds: int | None = None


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
class ReadInboxResponse:
    through_id: int


@dataclasses.dataclass(frozen=True)
class ReadConversationRequest:
    conversation_id: str
    through_id: int


@dataclasses.dataclass(frozen=True)
class ReadConversationResponse:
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
class RespondResponse:
    prompt_id: str
    conversation_id: str
    accepted: bool
    reason: PromptCloseReason


@dataclasses.dataclass(frozen=True)
class SlashCommand:
    name: str
    description: str
    aliases: tuple[str, ...] = ()
    args_hint: str | None = None
    category: str | None = None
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
class ShareScreenResponse:
    accepted: bool


@dataclasses.dataclass(frozen=True)
class ReportPhoneActionRequest:
    request_id: str
    report: phone_domain.Report


@dataclasses.dataclass(frozen=True)
class ReportPhoneActionResponse:
    accepted: bool


@dataclasses.dataclass(frozen=True)
class StartLiveRequest:
    conversation_id: str
    offer_sdp: str = dataclasses.field(repr=False)
    voice: str | None = None
    language: str | None = None
    time_zone: str | None = None
    agent_name: str | None = None


@dataclasses.dataclass(frozen=True)
class StartLiveResponse:
    call_id: str
    answer_sdp: str = dataclasses.field(repr=False)


@dataclasses.dataclass(frozen=True)
class LookAtScreenRequest:
    jpeg: bytes = dataclasses.field(repr=False)
    question: str | None = dataclasses.field(default=None, repr=False)
    agent_name: str | None = None


@dataclasses.dataclass(frozen=True)
class LookAtScreenResponse:
    text: str | None = dataclasses.field(repr=False)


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
    conversation_id: str
    title: str
    title_source: ConversationTitleSource


@dataclasses.dataclass(frozen=True)
class DeleteRequest:
    conversation_id: str


@dataclasses.dataclass(frozen=True)
class DeleteResponse:
    conversation_id: str
    deleted: bool


@dataclasses.dataclass(frozen=True)
class ActivityStep:
    step_id: str
    kind: StepKind
    status: StepStatus
    timestamp_ms: int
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


@dataclasses.dataclass(frozen=True)
class HistoryRequest:
    conversation_id: str
    after_id: int | None = None
    before_id: int | None = None
    limit: int | None = None
    fingerprint: str | None = None


@dataclasses.dataclass(frozen=True)
class HistoryResponse:
    conversation_id: str
    messages: tuple[HistoryMessage, ...]
    has_more: bool
    unchanged: bool
    fingerprint: str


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
    pair_handler: PairHandler | None = None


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
        self.requested_version = requested_version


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
    def __init__(self, *, resets_at_ms: int, provider_message: str | None) -> None:
        super().__init__("the voice allowance is used up")
        self.resets_at_ms = resets_at_ms
        self.provider_message = provider_message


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
    @classmethod
    def empty_device_name(cls) -> InvalidParamsError:
        return cls("device_name must not be empty")

    @classmethod
    def device_name_too_long(cls, max_length: int) -> InvalidParamsError:
        return cls(f"device_name must be at most {max_length} characters")

    @classmethod
    def device_name_control_chars(cls) -> InvalidParamsError:
        return cls("device_name must not contain control characters")


class EncryptedMessageChannel(Protocol):
    async def send_message(self, payload: bytes) -> None: ...

    async def recv_message(self) -> bytes | None: ...

    async def close(self) -> None: ...


class PairHandler(Protocol):
    async def handle_pair(self, request: PairRequest) -> PairResponse: ...


class PushHandler(Protocol):
    async def handle_begin_push(
        self, request: BeginPushRequest
    ) -> BeginPushResponse: ...

    async def handle_confirm_push(
        self, request: ConfirmPushRequest
    ) -> ConfirmPushResponse: ...

    async def handle_clear_push(
        self, request: ClearPushRequest
    ) -> ClearPushResponse: ...

    async def handle_ack(self, request: AckRequest) -> AckResponse: ...


class SendHandler(Protocol):
    async def handle_send(self, request: SendRequest) -> SendResponse: ...


class GetAttachmentHandler(Protocol):
    async def handle_get_attachment(
        self, request: GetAttachmentRequest
    ) -> GetAttachmentResponse: ...


class AddSpokenLinesHandler(Protocol):
    async def handle_add_spoken_lines(
        self, request: AddSpokenLinesRequest
    ) -> AddSpokenLinesResponse: ...


class CancelQueuedHandler(Protocol):
    async def handle_cancel_queued(
        self, request: CancelQueuedRequest
    ) -> CancelQueuedResponse: ...


class StopHandler(Protocol):
    async def handle_stop(self, request: StopRequest) -> StopResponse: ...


class SyncHandler(Protocol):
    async def handle_sync(self, request: SyncRequest) -> SyncResponse: ...


class ReadInboxHandler(Protocol):
    async def handle_read_inbox(
        self,
        request: ReadInboxRequest,
    ) -> ReadInboxResponse: ...


class ReadConversationHandler(Protocol):
    async def handle_read_conversation(
        self, request: ReadConversationRequest
    ) -> ReadConversationResponse: ...


class RenameHandler(Protocol):
    async def handle_rename(self, request: RenameRequest) -> RenameResponse: ...


class DeleteHandler(Protocol):
    async def handle_delete(self, request: DeleteRequest) -> DeleteResponse: ...


class HistoryHandler(Protocol):
    async def handle_history(self, request: HistoryRequest) -> HistoryResponse: ...


class SearchHandler(Protocol):
    async def handle_search(self, request: SearchRequest) -> SearchResponse: ...


class RespondHandler(Protocol):
    async def handle_respond(self, request: RespondRequest) -> RespondResponse: ...


class CommandsHandler(Protocol):
    async def handle_commands(self, request: CommandsRequest) -> CommandsResponse: ...


@dataclasses.dataclass(frozen=True)
class ActivePairingChallenge:
    challenge_id: str
    psk: bytes
    pair_handler: PairHandler


class PairingChallengeProvider(Protocol):
    def active_challenge(self) -> ActivePairingChallenge | None: ...


class EventSender(Protocol):
    async def send_event(
        self,
        method: str,
        params: Mapping[str, object],
    ) -> None: ...


class ShareScreenHandler(Protocol):
    async def handle_share_screen(
        self, session: EventSender, request: ShareScreenRequest
    ) -> ShareScreenResponse: ...


class ReportPhoneActionHandler(Protocol):
    async def handle_report_phone_action(
        self, session: EventSender, request: ReportPhoneActionRequest
    ) -> ReportPhoneActionResponse: ...


class LiveHandler(Protocol):
    @property
    def can_start_live(self) -> bool: ...

    async def handle_start_live(
        self, request: StartLiveRequest
    ) -> StartLiveResponse: ...

    async def handle_look_at_screen(
        self, request: LookAtScreenRequest
    ) -> LookAtScreenResponse: ...

    async def handle_live_status(
        self, request: LiveStatusRequest
    ) -> LiveStatusResponse: ...

    async def handle_check_telling(
        self, request: CheckTellingRequest
    ) -> CheckTellingResponse: ...


@dataclasses.dataclass(frozen=True)
class SessionVisibility:
    conversation_id: str | None = None
    previews: frozenset[str] = frozenset()
    screen_conversation_id: str | None = None
    can_control_phone: bool = False
    telling_conversation_id: str | None = None

    @property
    def controlled_conversation_id(self) -> str | None:
        return self.screen_conversation_id if self.can_control_phone else None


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
    async def serve_channel(self, channel: EncryptedMessageChannel) -> None: ...


@dataclasses.dataclass(frozen=True)
class RpcHandlers:
    pair_handler: PairHandler | None = None
    send_handler: SendHandler | None = None
    get_attachment_handler: GetAttachmentHandler | None = None
    stop_handler: StopHandler | None = None
    cancel_queued_handler: CancelQueuedHandler | None = None
    add_spoken_lines_handler: AddSpokenLinesHandler | None = None
    sync_handler: SyncHandler | None = None
    rename_handler: RenameHandler | None = None
    delete_handler: DeleteHandler | None = None
    history_handler: HistoryHandler | None = None
    search_handler: SearchHandler | None = None
    respond_handler: RespondHandler | None = None
    commands_handler: CommandsHandler | None = None
    read_inbox_handler: ReadInboxHandler | None = None
    read_conversation_handler: ReadConversationHandler | None = None
    push_handler: PushHandler | None = None
    share_screen_handler: ShareScreenHandler | None = None
    report_phone_action_handler: ReportPhoneActionHandler | None = None
    live_handler: LiveHandler | None = None


class CoreRpcService:
    def __init__(
        self,
        *,
        plugin_version: str,
        handlers: RpcHandlers | None = None,
    ) -> None:
        resolved = handlers if handlers is not None else RpcHandlers()
        self._plugin_version = plugin_version
        self._pair_handler = resolved.pair_handler
        self._push_handler = resolved.push_handler
        self._send_handler = resolved.send_handler
        self._get_attachment_handler = resolved.get_attachment_handler
        self._stop_handler = resolved.stop_handler
        self._cancel_queued_handler = resolved.cancel_queued_handler
        self._add_spoken_lines_handler = resolved.add_spoken_lines_handler
        self._sync_handler = resolved.sync_handler
        self._read_inbox_handler = resolved.read_inbox_handler
        self._read_conversation_handler = resolved.read_conversation_handler
        self._rename_handler = resolved.rename_handler
        self._delete_handler = resolved.delete_handler
        self._history_handler = resolved.history_handler
        self._search_handler = resolved.search_handler
        self._respond_handler = resolved.respond_handler
        self._commands_handler = resolved.commands_handler
        self._share_screen_handler = resolved.share_screen_handler
        self._report_phone_action_handler = resolved.report_phone_action_handler
        self._live_handler = resolved.live_handler

    def handle_hello(self, request: HelloRequest) -> HelloResponse:
        if request.protocol_version != PROTOCOL_VERSION:
            raise UnsupportedProtocolVersionError(request.protocol_version)
        return HelloResponse(
            protocol_version=PROTOCOL_VERSION,
            plugin_version=self._plugin_version,
            can_start_live=(
                self._live_handler is not None and self._live_handler.can_start_live
            ),
        )

    async def handle_pair(self, request: PairRequest) -> PairResponse:
        device_name = _normalize_device_name(request.device_name)
        if self._pair_handler is None:
            raise PairingUnavailableError
        return await self._pair_handler.handle_pair(
            PairRequest(device_name=device_name),
        )

    def _require_push_handler(self) -> PushHandler:
        if self._push_handler is None:
            raise UnauthorizedError
        return self._push_handler

    async def handle_begin_push(self, request: BeginPushRequest) -> BeginPushResponse:
        return await self._require_push_handler().handle_begin_push(request)

    async def handle_confirm_push(
        self, request: ConfirmPushRequest
    ) -> ConfirmPushResponse:
        return await self._require_push_handler().handle_confirm_push(request)

    async def handle_clear_push(self, request: ClearPushRequest) -> ClearPushResponse:
        return await self._require_push_handler().handle_clear_push(request)

    async def handle_ack(self, request: AckRequest) -> AckResponse:
        return await self._require_push_handler().handle_ack(request)

    def require_send_handler(self) -> SendHandler:
        if self._send_handler is None:
            raise UnauthorizedError
        return self._send_handler

    async def handle_get_attachment(
        self, request: GetAttachmentRequest
    ) -> GetAttachmentResponse:
        if self._get_attachment_handler is None:
            raise UnauthorizedError
        return await self._get_attachment_handler.handle_get_attachment(request)

    async def handle_cancel_queued(
        self, request: CancelQueuedRequest
    ) -> CancelQueuedResponse:
        if self._cancel_queued_handler is None:
            raise UnauthorizedError
        return await self._cancel_queued_handler.handle_cancel_queued(request)

    async def handle_add_spoken_lines(
        self, request: AddSpokenLinesRequest
    ) -> AddSpokenLinesResponse:
        if self._add_spoken_lines_handler is None:
            raise UnauthorizedError
        return await self._add_spoken_lines_handler.handle_add_spoken_lines(request)

    async def handle_stop(self, request: StopRequest) -> StopResponse:
        if self._stop_handler is None:
            raise UnauthorizedError
        return await self._stop_handler.handle_stop(request)

    async def handle_sync(self, request: SyncRequest) -> SyncResponse:
        if self._sync_handler is None:
            raise UnauthorizedError
        return await self._sync_handler.handle_sync(request)

    async def handle_read_inbox(self, request: ReadInboxRequest) -> ReadInboxResponse:
        if self._read_inbox_handler is None:
            raise UnauthorizedError
        return await self._read_inbox_handler.handle_read_inbox(request)

    async def handle_read_conversation(
        self, request: ReadConversationRequest
    ) -> ReadConversationResponse:
        if self._read_conversation_handler is None:
            raise UnauthorizedError
        return await self._read_conversation_handler.handle_read_conversation(request)

    async def handle_rename(self, request: RenameRequest) -> RenameResponse:
        if self._rename_handler is None:
            raise UnauthorizedError
        return await self._rename_handler.handle_rename(request)

    async def handle_delete(self, request: DeleteRequest) -> DeleteResponse:
        if self._delete_handler is None:
            raise UnauthorizedError
        return await self._delete_handler.handle_delete(request)

    async def handle_history(self, request: HistoryRequest) -> HistoryResponse:
        if self._history_handler is None:
            raise UnauthorizedError
        return await self._history_handler.handle_history(request)

    async def handle_search(self, request: SearchRequest) -> SearchResponse:
        if self._search_handler is None:
            raise UnauthorizedError
        return await self._search_handler.handle_search(request)

    async def handle_respond(self, request: RespondRequest) -> RespondResponse:
        if self._respond_handler is None:
            raise UnauthorizedError
        return await self._respond_handler.handle_respond(request)

    async def handle_commands(self, request: CommandsRequest) -> CommandsResponse:
        if self._commands_handler is None:
            raise UnauthorizedError
        return await self._commands_handler.handle_commands(request)

    async def handle_share_screen(
        self, session: EventSender, request: ShareScreenRequest
    ) -> ShareScreenResponse:
        if self._share_screen_handler is None:
            raise UnauthorizedError
        return await self._share_screen_handler.handle_share_screen(session, request)

    async def handle_report_phone_action(
        self, session: EventSender, request: ReportPhoneActionRequest
    ) -> ReportPhoneActionResponse:
        if self._report_phone_action_handler is None:
            raise UnauthorizedError
        return await self._report_phone_action_handler.handle_report_phone_action(
            session, request
        )

    async def handle_start_live(self, request: StartLiveRequest) -> StartLiveResponse:
        if self._live_handler is None:
            raise UnauthorizedError
        return await self._live_handler.handle_start_live(request)

    async def handle_look_at_screen(
        self, request: LookAtScreenRequest
    ) -> LookAtScreenResponse:
        if self._live_handler is None:
            raise UnauthorizedError
        return await self._live_handler.handle_look_at_screen(request)

    async def handle_live_status(
        self, request: LiveStatusRequest
    ) -> LiveStatusResponse:
        if self._live_handler is None:
            raise UnauthorizedError
        return await self._live_handler.handle_live_status(request)

    async def handle_check_telling(
        self, request: CheckTellingRequest
    ) -> CheckTellingResponse:
        if self._live_handler is None:
            raise UnauthorizedError
        return await self._live_handler.handle_check_telling(request)


def _normalize_device_name(raw_name: str) -> str:
    trimmed = raw_name.strip()
    if not trimmed:
        raise InvalidParamsError.empty_device_name()
    if len(trimmed) > MAX_DEVICE_NAME_LENGTH:
        raise InvalidParamsError.device_name_too_long(MAX_DEVICE_NAME_LENGTH)
    if any(unicodedata.category(ch) == "Cc" for ch in trimmed):
        raise InvalidParamsError.device_name_control_chars()
    return trimmed
