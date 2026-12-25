from __future__ import annotations

import enum
import itertools
import json
from typing import TYPE_CHECKING, Annotated, TypeAlias, TypeVar

import pydantic

from apollo_plugin.chat import activity, talk
from apollo_plugin.chat import attachments as media
from apollo_plugin.chat import domain as chat_domain
from apollo_plugin.live import call_context as live_context
from apollo_plugin.live import domain as live_domain
from apollo_plugin.noise import domain as noise_domain
from apollo_plugin.phone import domain as phone_domain
from apollo_plugin.rpc import domain as rpc_domain
from apollo_plugin.screen import domain as screen_domain
from apollo_plugin.screen import jpeg as screen_jpeg
from apollo_plugin.shared import schema

if TYPE_CHECKING:
    from collections.abc import Iterable

PAGE_BUDGET = noise_domain.DEFAULT_MAX_MESSAGE_BYTES - 1024

REASON_UNSUPPORTED_PROTOCOL_VERSION = "unsupported_protocol_version"
REASON_PAIRING_UNAVAILABLE = "pairing_unavailable"
REASON_UNAUTHORIZED = "unauthorized"
REASON_GATEWAY_UNAVAILABLE = "gateway_unavailable"
REASON_INVALID_PARAMS = "invalid_params"
REASON_NOT_FOUND = "not_found"
REASON_CONFLICT = "conflict"
REASON_LIVE_NOT_SIGNED_IN = "live_not_signed_in"
REASON_LIVE_USED_UP = "live_used_up"
REASON_LIVE_REFUSED = "live_refused"
REASON_LIVE_UNAVAILABLE = "live_unavailable"
REASON_LIVE_TOO_SLOW = "live_too_slow"

_InboxCardId: TypeAlias = Annotated[int, schema.POSITIVE_ROW_ID]
_MessageId: TypeAlias = Annotated[int, schema.POSITIVE_ROW_ID]
_EventId: TypeAlias = Annotated[str, pydantic.Field(min_length=1, max_length=128)]
_PushNonce: TypeAlias = Annotated[
    str, pydantic.Field(pattern="^[A-Za-z0-9_-]{42}[AEIMQUYcgkosw048]$", repr=False)
]


class ApolloWireModel(pydantic.BaseModel):
    model_config = pydantic.ConfigDict(
        strict=True,
        json_schema_serialization_defaults_required=True,
    )


def fits_page(result: ApolloWireModel) -> bool:
    remaining = PAGE_BUDGET
    for part in json.JSONEncoder().iterencode(result.model_dump(mode="json")):
        remaining -= len(part)
        if remaining < 0:
            return False
    return True


class WireTurnStatus(enum.StrEnum):
    STARTED = "started"
    FINISHED = "finished"
    STOPPED = "stopped"
    FAILED = "failed"


class WireMessageRole(enum.StrEnum):
    USER = "user"
    ASSISTANT = "assistant"


class WireTitleSource(enum.StrEnum):
    DERIVED = "derived"
    LLM = "llm"
    USER = "user"


class WireConversationAction(enum.StrEnum):
    CREATED = "created"
    UPDATED = "updated"
    DELETED = "deleted"


class WireSpeaker(enum.StrEnum):
    USER = "user"
    VOICE = "voice"


class WireStepKind(enum.StrEnum):
    THOUGHT = "thought"
    TOOL = "tool"


class WireStepStatus(enum.StrEnum):
    RUNNING = "running"
    COMPLETED = "completed"
    FAILED = "failed"


class WirePromptKind(enum.StrEnum):
    QUESTION = "question"
    APPROVAL = "approval"
    MODEL_PICKER = "model_picker"
    CHOICE_PICKER = "choice_picker"
    SLASH_CONFIRM = "slash_confirm"


class WirePromptActionStyle(enum.StrEnum):
    PRIMARY = "primary"
    SECONDARY = "secondary"
    DANGER = "danger"


class WirePromptCloseReason(enum.StrEnum):
    ANSWERED = "answered"
    SKIPPED = "skipped"
    TIMED_OUT = "timed_out"
    CANCELLED = "cancelled"


class WireScreenError(enum.StrEnum):
    CLOSED = "closed"
    DENIED = "denied"
    BLOCKED = "blocked"
    FAILED = "failed"


class WirePhoneActionKind(enum.StrEnum):
    OPEN_APP = "open_app"
    OPEN_LINK = "open_link"
    TAP = "tap"
    TYPE = "type"
    SCROLL = "scroll"
    SWIPE = "swipe"
    PRESS_KEY = "press_key"
    PERFORM = "perform"


class WireTapGesture(enum.StrEnum):
    TAP = "tap"
    DOUBLE_TAP = "double_tap"
    LONG_PRESS = "long_press"


class WireScrollDirection(enum.StrEnum):
    UP = "up"
    DOWN = "down"
    LEFT = "left"
    RIGHT = "right"


class WirePhoneKey(enum.StrEnum):
    BACK = "back"
    HOME = "home"
    RECENTS = "recents"
    ENTER = "enter"
    NOTIFICATIONS = "notifications"
    QUICK_SETTINGS = "quick_settings"


class WirePhoneError(enum.StrEnum):
    CLOSED = "closed"
    STOPPED = "stopped"
    OFF = "off"
    EXPIRED = "expired"
    FORBIDDEN = "forbidden"
    STALE = "stale"
    NOT_FOUND = "not_found"
    FAILED = "failed"
    INTERRUPTED = "interrupted"


class VisibilityParams(ApolloWireModel):
    conversation_id: str | None
    previews: list[str]
    screen_conversation_id: str | None = pydantic.Field(
        default=None, exclude_if=lambda value: value is None
    )
    can_control_phone: bool = pydantic.Field(
        default=False, exclude_if=lambda value: not value
    )
    telling_conversation_id: str | None = pydantic.Field(
        default=None, exclude_if=lambda value: value is None
    )

    def to_domain(self) -> rpc_domain.SessionVisibility:
        try:
            for item in (
                self.conversation_id,
                self.screen_conversation_id,
                self.telling_conversation_id,
            ):
                if item is not None:
                    chat_domain.validate_conversation_id(item)
            previews = frozenset(
                chat_domain.validate_conversation_id(item) for item in self.previews
            )
        except chat_domain.InvalidChatParamsError as exc:
            raise rpc_domain.InvalidParamsError(exc.details) from exc
        return rpc_domain.SessionVisibility(
            conversation_id=self.conversation_id,
            previews=previews,
            screen_conversation_id=self.screen_conversation_id,
            can_control_phone=self.can_control_phone,
            telling_conversation_id=self.telling_conversation_id,
        )


class VisibilityResult(ApolloWireModel):
    pass


class SyncPositionWire(ApolloWireModel):
    inbox_revision: int = pydantic.Field(ge=0, le=2**63 - 1)
    conversation_cursor: str | None = pydantic.Field(
        default=None, max_length=128, exclude_if=lambda value: value is None
    )


class HelloParams(ApolloWireModel):
    protocol_version: int
    sync_from: SyncPositionWire | None = pydantic.Field(
        default=None, exclude_if=lambda value: value is None
    )


class HelloResult(ApolloWireModel):
    protocol_version: int
    plugin_version: str
    min_protocol_version: int
    max_protocol_version: int
    can_start_live: bool = pydantic.Field(
        default=False, exclude_if=lambda value: not value
    )


class PairParams(ApolloWireModel):
    device_name: str


class PairResult(ApolloWireModel):
    device_id: str
    device_secret: str
    preview_key: str


class _PushParams(ApolloWireModel):
    model_config = pydantic.ConfigDict(extra="forbid", hide_input_in_errors=True)


class BeginPushParams(_PushParams):
    fid: str = pydantic.Field(pattern="^[A-Za-z0-9_-]{22}$", repr=False)
    request_id: _PushNonce


class BeginPushResult(ApolloWireModel):
    authorized: bool


class ConfirmPushParams(BeginPushParams):
    challenge: _PushNonce


class ConfirmPushResult(ApolloWireModel):
    model_config = pydantic.ConfigDict(extra="forbid")


class ClearPushParams(_PushParams):
    pass


class ClearPushResult(ApolloWireModel):
    model_config = pydantic.ConfigDict(extra="forbid")


class AckParams(_PushParams):
    event_id: _EventId
    is_seen: bool = pydantic.Field(default=True, exclude_if=lambda value: value)


class AckResult(ApolloWireModel):
    ok: bool


_AttachmentId: TypeAlias = Annotated[str, pydantic.Field(pattern="^[0-9a-f]{32}$")]


_Sha256: TypeAlias = Annotated[str, pydantic.Field(pattern=r"^[0-9a-f]{64}$")]
_Offset: TypeAlias = Annotated[int, pydantic.Field(ge=0, lt=media.MAX_BYTES)]


class UploadOffsetParams(ApolloWireModel):
    client_message_id: str = pydantic.Field(
        min_length=1, max_length=chat_domain.MAX_IDENTIFIER_LENGTH
    )


class UploadOffsetResult(ApolloWireModel):
    next_offset: int = pydantic.Field(ge=0, le=media.MAX_BYTES)


class UploadChunkParams(ApolloWireModel):
    model_config = pydantic.ConfigDict(extra="forbid", hide_input_in_errors=True)
    client_message_id: str = pydantic.Field(
        min_length=1, max_length=chat_domain.MAX_IDENTIFIER_LENGTH
    )
    offset: _Offset
    data: bytes = pydantic.Field(min_length=1, max_length=media.CHUNK_BYTES, repr=False)


class UploadChunkResult(ApolloWireModel):
    next_offset: int = pydantic.Field(gt=0, le=media.MAX_BYTES)


class UploadWire(ApolloWireModel):
    model_config = pydantic.ConfigDict(extra="forbid", hide_input_in_errors=True)
    name: str = pydantic.Field(min_length=1, max_length=media.MAX_NAME_BYTES)
    mime_type: str = pydantic.Field(
        pattern=media.MIME_PATTERN, max_length=media.MAX_MIME_LENGTH
    )
    size_bytes: int = pydantic.Field(gt=0, le=media.MAX_BYTES)
    sha256: _Sha256 | None = pydantic.Field(
        default=None, exclude_if=lambda value: value is None
    )
    inline_image: bool


class AttachmentWire(ApolloWireModel):
    id: _AttachmentId
    name: str
    mime_type: str
    size_bytes: int = pydantic.Field(gt=0, le=media.MAX_BYTES)
    inline_image: bool = pydantic.Field(
        default=False, exclude_if=lambda value: not value
    )


class GetAttachmentParams(ApolloWireModel):
    model_config = pydantic.ConfigDict(extra="forbid", hide_input_in_errors=True)
    id: _AttachmentId
    offset: _Offset = 0


class GetAttachmentResult(ApolloWireModel):
    data: bytes = pydantic.Field(max_length=media.CHUNK_BYTES, repr=False)
    file_sha256: _Sha256 | None = pydantic.Field(
        default=None, exclude_if=lambda value: value is None
    )


_Item = TypeVar("_Item")
_OmitEmptyList: TypeAlias = Annotated[
    list[_Item],
    pydantic.Field(
        default_factory=list,
        exclude_if=lambda value: not value,
        json_schema_extra={"minItems": 1},
    ),
]


class SpokenTurnWire(ApolloWireModel):
    speaker: WireSpeaker = pydantic.Field(strict=False)
    text: str = pydantic.Field(min_length=1, max_length=live_context.MAX_TURN_LENGTH)


class SpokenLineWire(ApolloWireModel):
    speaker: WireSpeaker = pydantic.Field(strict=False)
    text: str = pydantic.Field(min_length=1)
    is_request: bool = pydantic.Field(default=False, exclude_if=lambda value: not value)


class SendParams(ApolloWireModel):
    model_config = pydantic.ConfigDict(hide_input_in_errors=True)
    conversation_id: str
    client_message_id: str
    text: str
    inbox_card_id: _InboxCardId | None = pydantic.Field(
        default=None, exclude_if=lambda value: value is None
    )
    attachments: _OmitEmptyList[UploadWire] = pydantic.Field(max_length=media.MAX_COUNT)
    data: bytes | None = pydantic.Field(
        default=None,
        max_length=media.CHUNK_BYTES,
        repr=False,
        exclude_if=lambda value: value is None,
    )
    can_show_screen: bool = pydantic.Field(
        default=False, exclude_if=lambda value: not value
    )
    can_control_phone: bool = pydantic.Field(
        default=False, exclude_if=lambda value: not value
    )
    from_live: bool = pydantic.Field(default=False, exclude_if=lambda value: not value)
    call_context: _OmitEmptyList[SpokenTurnWire] = pydantic.Field(
        max_length=live_context.MAX_TURNS
    )
    spoken_lines: _OmitEmptyList[SpokenLineWire] = pydantic.Field(
        max_length=talk.MAX_LINES
    )


class SendResult(ApolloWireModel):
    conversation_id: str
    client_message_id: str
    deduplicated: bool
    pending: bool = pydantic.Field(default=False, exclude_if=lambda value: not value)
    attachments: _OmitEmptyList[AttachmentWire]


class AddSpokenLinesParams(ApolloWireModel):
    model_config = pydantic.ConfigDict(hide_input_in_errors=True)
    conversation_id: str
    lines: list[SpokenLineWire] = pydantic.Field(
        min_length=1, max_length=talk.MAX_LINES
    )


class AddSpokenLinesResult(ApolloWireModel):
    added: bool


class CancelQueuedParams(ApolloWireModel):
    conversation_id: str
    client_message_id: str


class CancelQueuedResult(ApolloWireModel):
    cancelled: bool


class PendingMessageParams(ApolloWireModel):
    conversation_id: str
    client_message_id: str
    text: str
    is_queued: bool
    removed: bool
    attachments: list[AttachmentWire]


class StopParams(ApolloWireModel):
    conversation_id: str


class StopResult(ApolloWireModel):
    conversation_id: str
    stopped: bool


class ConversationSummaryWire(ApolloWireModel):
    conversation_id: str
    title: str | None = None
    emoji: str | None = pydantic.Field(
        default=None, exclude_if=lambda value: value is None
    )
    title_source: WireTitleSource | None = None
    latest_message_id: int | None = None
    latest_message_preview: str | None = None
    last_read_message_id: _MessageId | None = pydantic.Field(
        default=None, exclude_if=lambda value: value is None
    )
    created_at_ms: int
    updated_at_ms: int


class SyncParams(SyncPositionWire):
    known_prompt_ids: list[str] = pydantic.Field(default_factory=list)
    continuation: int | None = pydantic.Field(
        default=None, gt=0, exclude_if=lambda value: value is None
    )


class PromptChoiceWire(ApolloWireModel):
    label: str
    recommended: bool = False


class QuestionPromptWire(ApolloWireModel):
    question: str
    choices: list[PromptChoiceWire] = pydantic.Field(default_factory=list)
    multi_select: bool = False
    allow_free_text: bool = True
    allow_skip: bool = True


class ApprovalActionWire(ApolloWireModel):
    label: str
    choice: str
    style: WirePromptActionStyle


class ApprovalPromptWire(ApolloWireModel):
    command: str
    reason: str | None = None
    actions: list[ApprovalActionWire]
    smart_denied: bool = False
    timeout_seconds: int | None = None


class ModelPickerModelWire(ApolloWireModel):
    model_id: str
    label: str
    is_current: bool = False
    usage_badge: str | None = None


class ModelPickerProviderWire(ApolloWireModel):
    slug: str
    name: str
    is_current: bool = False
    total_models: int = 0
    plan_line: str | None = None
    models: list[ModelPickerModelWire] = pydantic.Field(default_factory=list)


class ModelPickerPromptWire(ApolloWireModel):
    current_model: str | None = None
    current_provider: str | None = None
    current_provider_name: str | None = None
    providers: list[ModelPickerProviderWire] = pydantic.Field(default_factory=list)
    timeout_seconds: int | None = None


class ChoicePickerOptionWire(ApolloWireModel):
    value: str
    label: str
    is_current: bool = False


class ChoicePickerPromptWire(ApolloWireModel):
    title: str
    subtitle: str | None = None
    choices: list[ChoicePickerOptionWire] = pydantic.Field(default_factory=list)
    allow_cancel: bool = True
    is_offer: bool = False
    timeout_seconds: int | None = None


class SlashConfirmActionWire(ApolloWireModel):
    label: str
    choice: str
    style: WirePromptActionStyle


class SlashConfirmPromptWire(ApolloWireModel):
    title: str
    message: str
    actions: list[SlashConfirmActionWire]
    timeout_seconds: int | None = None


class _AcknowledgableEvent(ApolloWireModel):
    event_id: _EventId | None = pydantic.Field(
        default=None,
        exclude_if=lambda value: value is None,
    )


class PromptEventParams(_AcknowledgableEvent):
    prompt_id: str
    conversation_id: str
    kind: WirePromptKind
    timestamp_ms: int
    question: QuestionPromptWire | None = None
    approval: ApprovalPromptWire | None = None
    model_picker: ModelPickerPromptWire | None = None
    choice_picker: ChoicePickerPromptWire | None = None
    slash_confirm: SlashConfirmPromptWire | None = None


class PromptClosedEventParams(ApolloWireModel):
    prompt_id: str
    conversation_id: str
    kind: WirePromptKind
    reason: WirePromptCloseReason
    timestamp_ms: int


class RespondParams(ApolloWireModel):
    prompt_id: str
    conversation_id: str
    choice: str | None = None
    choices: list[str] | None = None
    provider: str | None = None
    text: str | None = None
    skip: bool = False
    cancel: bool = False


class RespondResult(ApolloWireModel):
    prompt_id: str
    conversation_id: str
    accepted: bool
    reason: WirePromptCloseReason


class CommandsParams(ApolloWireModel):
    pass


class SlashCommandWire(ApolloWireModel):
    name: str
    description: str
    aliases: list[str] = pydantic.Field(default_factory=list)
    args_hint: str | None = None
    category: str | None = None
    subcommands: list[str] = pydantic.Field(default_factory=list)


class CommandsResult(ApolloWireModel):
    commands: list[SlashCommandWire] = pydantic.Field(default_factory=list)


_Elements: TypeAlias = Annotated[
    str,
    pydantic.Field(max_length=screen_domain.MAX_ELEMENTS_LENGTH),
]


class ScreenRequestEventParams(ApolloWireModel):
    request_id: str
    conversation_id: str
    picture: bool = pydantic.Field(default=True, exclude_if=lambda value: value)
    elements: bool = pydantic.Field(default=False, exclude_if=lambda value: not value)


class ShareScreenParams(ApolloWireModel):
    model_config = pydantic.ConfigDict(extra="forbid", hide_input_in_errors=True)
    request_id: str
    app: str | None = pydantic.Field(
        default=None, exclude_if=lambda value: value is None
    )
    data: bytes | None = pydantic.Field(
        default=None,
        min_length=1,
        max_length=screen_domain.MAX_JPEG_BYTES,
        repr=False,
        exclude_if=lambda value: value is None,
    )
    elements: _Elements | None = pydantic.Field(
        default=None, repr=False, exclude_if=lambda value: value is None
    )
    error: WireScreenError | None = pydantic.Field(
        default=None, strict=False, exclude_if=lambda value: value is None
    )


class ShareScreenResult(ApolloWireModel):
    accepted: bool


class PhoneActionWire(ApolloWireModel):
    kind: WirePhoneActionKind
    app: str | None = pydantic.Field(
        default=None, exclude_if=lambda value: value is None
    )
    link: str | None = pydantic.Field(
        default=None, exclude_if=lambda value: value is None
    )
    element: int | None = pydantic.Field(
        default=None, exclude_if=lambda value: value is None
    )
    x: int | None = pydantic.Field(default=None, exclude_if=lambda value: value is None)
    y: int | None = pydantic.Field(default=None, exclude_if=lambda value: value is None)
    gesture: WireTapGesture | None = pydantic.Field(
        default=None, exclude_if=lambda value: value is None
    )
    text: str | None = pydantic.Field(
        default=None, repr=False, exclude_if=lambda value: value is None
    )
    replace: bool | None = pydantic.Field(
        default=None, exclude_if=lambda value: value is None
    )
    submit: bool | None = pydantic.Field(
        default=None, exclude_if=lambda value: value is None
    )
    direction: WireScrollDirection | None = pydantic.Field(
        default=None, exclude_if=lambda value: value is None
    )
    to_x: int | None = pydantic.Field(
        default=None, exclude_if=lambda value: value is None
    )
    to_y: int | None = pydantic.Field(
        default=None, exclude_if=lambda value: value is None
    )
    hold: bool | None = pydantic.Field(
        default=None, exclude_if=lambda value: value is None
    )
    key: WirePhoneKey | None = pydantic.Field(
        default=None, exclude_if=lambda value: value is None
    )
    name: str | None = pydantic.Field(
        default=None, exclude_if=lambda value: value is None
    )
    value: str | None = pydantic.Field(
        default=None, repr=False, exclude_if=lambda value: value is None
    )


class PhoneActionEventParams(ApolloWireModel):
    request_id: str
    conversation_id: str
    action: PhoneActionWire


class ReportPhoneActionParams(ApolloWireModel):
    model_config = pydantic.ConfigDict(extra="forbid", hide_input_in_errors=True)
    request_id: str
    app: str | None = pydantic.Field(
        default=None, exclude_if=lambda value: value is None
    )
    target: str | None = pydantic.Field(
        default=None, max_length=200, exclude_if=lambda value: value is None
    )
    elements: _Elements | None = pydantic.Field(
        default=None, repr=False, exclude_if=lambda value: value is None
    )
    error: WirePhoneError | None = pydantic.Field(
        default=None, strict=False, exclude_if=lambda value: value is None
    )
    detail: str | None = pydantic.Field(
        default=None, max_length=500, exclude_if=lambda value: value is None
    )


class ReportPhoneActionResult(ApolloWireModel):
    accepted: bool


_Locality: TypeAlias = Annotated[
    str | None,
    pydantic.Field(
        max_length=live_domain.MAX_LOCALITY_LENGTH,
        exclude_if=lambda value: value is None,
    ),
]


_AgentName: TypeAlias = Annotated[
    str | None,
    pydantic.Field(
        max_length=live_domain.MAX_AGENT_NAME_LENGTH,
        pattern=live_domain.AGENT_NAME_PATTERN,
        exclude_if=lambda value: value is None,
    ),
]


class StartLiveParams(ApolloWireModel):
    model_config = pydantic.ConfigDict(extra="forbid", hide_input_in_errors=True)
    conversation_id: str
    offer_sdp: str = pydantic.Field(
        min_length=1, max_length=live_domain.MAX_SDP_LENGTH, repr=False
    )
    voice: str | None = pydantic.Field(
        default=None,
        pattern=live_domain.VOICE_PATTERN,
        exclude_if=lambda value: value is None,
    )
    language: _Locality = None
    time_zone: _Locality = None
    agent_name: _AgentName = None


class StartLiveResult(ApolloWireModel):
    call_id: str
    answer_sdp: str = pydantic.Field(repr=False)


class LookAtScreenParams(ApolloWireModel):
    model_config = pydantic.ConfigDict(extra="forbid", hide_input_in_errors=True)
    data: bytes = pydantic.Field(
        min_length=1, max_length=screen_domain.MAX_JPEG_BYTES, repr=False
    )
    question: str | None = pydantic.Field(
        default=None,
        min_length=1,
        max_length=live_domain.MAX_QUESTION_LENGTH,
        repr=False,
        exclude_if=lambda value: value is None,
    )
    agent_name: _AgentName = None


class LookAtScreenResult(ApolloWireModel):
    text: str | None = pydantic.Field(
        default=None, repr=False, exclude_if=lambda value: value is None
    )


class LiveStatusParams(ApolloWireModel):
    pass


class LiveStatusResult(ApolloWireModel):
    is_signed_in: bool | None
    voices: list[Annotated[str, pydantic.Field(pattern=live_domain.VOICE_PATTERN)]]
    default_voice: str = pydantic.Field(pattern=live_domain.VOICE_PATTERN)


class SaidLineWire(ApolloWireModel):
    speaker: WireSpeaker = pydantic.Field(strict=False)
    text: str = pydantic.Field(
        min_length=1, max_length=live_domain.MAX_SAID_LINE_LENGTH, repr=False
    )
    cut_off: bool = pydantic.Field(default=False, exclude_if=lambda value: not value)


class CheckTellingParams(ApolloWireModel):
    model_config = pydantic.ConfigDict(extra="forbid", hide_input_in_errors=True)
    text: str = pydantic.Field(
        min_length=1, max_length=live_domain.MAX_TOLD_TEXT_LENGTH, repr=False
    )
    is_summary: bool = pydantic.Field(default=False, exclude_if=lambda value: not value)
    said: list[SaidLineWire] = pydantic.Field(
        min_length=1, max_length=live_domain.MAX_SAID_LINES
    )


class CheckTellingResult(ApolloWireModel):
    is_told: bool


class InboxCardWire(_AcknowledgableEvent):
    card_id: _InboxCardId
    title: str | None = None
    content: str
    created_at_ms: int
    is_read: bool
    conversation_id: str | None = None


class SyncResult(ApolloWireModel):
    conversation_cursor: str
    inbox_revision: int
    reset_conversations: bool
    continuation: int | None = pydantic.Field(
        default=None, exclude_if=lambda value: value is None
    )
    deleted_conversation_ids: list[str]
    closed_prompt_ids: list[str]
    inbox_prefix: str | None = pydantic.Field(
        default=None, exclude_if=lambda value: value is None
    )
    conversations: list[ConversationSummaryWire]
    prompts: list[PromptEventParams] = pydantic.Field(default_factory=list)
    inbox: list[InboxCardWire] = pydantic.Field(default_factory=list)


class SyncedEventParams(ApolloWireModel):
    result: SyncResult | None


class ReadInboxParams(ApolloWireModel):
    through_id: _InboxCardId


class ReadInboxResult(ApolloWireModel):
    through_id: _InboxCardId


class ReadConversationParams(ApolloWireModel):
    conversation_id: str
    through_id: _MessageId


class ReadConversationResult(ApolloWireModel):
    conversation_id: str
    through_id: _MessageId


class ConversationReadEventParams(ApolloWireModel):
    conversation_id: str
    through_id: _MessageId


class RenameParams(ApolloWireModel):
    conversation_id: str
    title: str


class RenameResult(ApolloWireModel):
    conversation_id: str
    title: str
    title_source: WireTitleSource


class DeleteParams(ApolloWireModel):
    conversation_id: str


class DeleteResult(ApolloWireModel):
    conversation_id: str
    deleted: bool


class ActivityStepWire(ApolloWireModel):
    step_id: str
    kind: WireStepKind
    status: WireStepStatus
    timestamp_ms: int
    duration_ms: int | None = None
    text: str | None = None
    tool_name: str | None = None
    arguments: str | None = None
    result: str | None = None
    error: str | None = None


class HistoryMessageWire(ApolloWireModel):
    message_id: int
    role: WireMessageRole
    content: str
    timestamp_ms: int
    client_message_id: str | None = None
    steps: list[ActivityStepWire] = pydantic.Field(default_factory=list)
    merged_client_message_ids: _OmitEmptyList[str]
    steering_lines: _OmitEmptyList[int]
    spoken_lines: _OmitEmptyList[SpokenLineWire]
    attachments: _OmitEmptyList[AttachmentWire]


class HistoryParams(ApolloWireModel):
    conversation_id: str
    after_id: int | None = None
    before_id: int | None = None
    limit: int | None = None
    fingerprint: str | None = None


class HistoryResult(ApolloWireModel):
    conversation_id: str
    messages: list[HistoryMessageWire]
    has_more: bool
    unchanged: bool
    fingerprint: str


class SearchParams(ApolloWireModel):
    query: str
    before_id: _MessageId | None = None


class SnippetPartWire(ApolloWireModel):
    text: str
    matched: bool


class ConversationMatchWire(ApolloWireModel):
    conversation_id: str
    message_id: _MessageId
    role: WireMessageRole
    timestamp_ms: int
    match_count: int
    snippet: list[SnippetPartWire]


class SearchResult(ApolloWireModel):
    matches: list[ConversationMatchWire]
    has_more: bool = pydantic.Field(default=False, exclude_if=lambda value: not value)


class TurnEventParams(_AcknowledgableEvent):
    conversation_id: str
    status: WireTurnStatus
    timestamp_ms: int
    client_message_id: str | None = None
    error: str | None = None


class CompletedActivityWire(ApolloWireModel):
    steps: list[ActivityStepWire]


class MessageEventParams(_AcknowledgableEvent):
    activity: CompletedActivityWire | None = pydantic.Field(
        default=None, exclude_if=lambda value: value is None
    )
    conversation_id: str
    role: WireMessageRole
    content: str
    timestamp_ms: int
    message_id: int | None = None
    client_message_id: str | None = None
    merged_client_message_ids: _OmitEmptyList[str]
    steering_lines: _OmitEmptyList[int]
    spoken_lines: _OmitEmptyList[SpokenLineWire]
    attachments: _OmitEmptyList[AttachmentWire]


class SpokenLinesEventParams(ApolloWireModel):
    conversation_id: str
    message_id: int
    lines: list[SpokenLineWire]


class DeltaEventParams(ApolloWireModel):
    conversation_id: str
    delta: str
    timestamp_ms: int
    reset: bool = False


class StepEventParams(ApolloWireModel):
    conversation_id: str
    step_id: str
    kind: WireStepKind
    status: WireStepStatus
    timestamp_ms: int
    duration_ms: int | None = None
    text: str | None = None
    tool_name: str | None = None
    arguments: str | None = None
    result: str | None = None
    error: str | None = None


class StepDeltaEventParams(ApolloWireModel):
    conversation_id: str
    step_id: str
    delta: str


class ActivityEventParams(ApolloWireModel):
    steps: list[StepEventParams]


class ConversationEventParams(ApolloWireModel):
    conversation_id: str
    action: WireConversationAction
    timestamp_ms: int
    emoji: str | None = pydantic.Field(
        default=None, exclude_if=lambda value: value is None
    )
    title: str | None = None
    title_source: WireTitleSource | None = None
    latest_message_id: int | None = None
    created_at_ms: int | None = None
    updated_at_ms: int | None = None


class RpcErrorData(ApolloWireModel):
    reason: str
    details: str
    min_protocol_version: int | None = None
    max_protocol_version: int | None = None
    resets_at_ms: int | None = pydantic.Field(
        default=None, exclude_if=lambda value: value is None
    )
    provider_message: str | None = pydantic.Field(
        default=None,
        max_length=live_domain.MAX_PROVIDER_MESSAGE_LENGTH,
        exclude_if=lambda value: value is None,
    )


def hello_params_to_domain(params: HelloParams) -> rpc_domain.HelloRequest:
    return rpc_domain.HelloRequest(protocol_version=params.protocol_version)


def sync_position_to_domain(position: SyncPositionWire) -> rpc_domain.SyncRequest:
    return rpc_domain.SyncRequest(
        inbox_revision=position.inbox_revision,
        conversation_cursor=position.conversation_cursor,
    )


def hello_result_from_domain(response: rpc_domain.HelloResponse) -> HelloResult:
    return HelloResult(
        protocol_version=response.protocol_version,
        plugin_version=response.plugin_version,
        min_protocol_version=response.protocol_version,
        max_protocol_version=response.protocol_version,
        can_start_live=response.can_start_live,
    )


def pair_params_to_domain(params: PairParams) -> rpc_domain.PairRequest:
    return rpc_domain.PairRequest(device_name=params.device_name)


def pair_result_from_domain(response: rpc_domain.PairResponse) -> PairResult:
    return PairResult(
        device_id=response.device_id,
        device_secret=response.device_secret,
        preview_key=response.preview_key,
    )


def begin_push_params_to_domain(params: BeginPushParams) -> rpc_domain.BeginPushRequest:
    return rpc_domain.BeginPushRequest(fid=params.fid, request_id=params.request_id)


def begin_push_result_from_domain(
    response: rpc_domain.BeginPushResponse,
) -> BeginPushResult:
    return BeginPushResult(authorized=response.authorized)


def confirm_push_params_to_domain(
    params: ConfirmPushParams,
) -> rpc_domain.ConfirmPushRequest:
    return rpc_domain.ConfirmPushRequest(
        fid=params.fid, request_id=params.request_id, challenge=params.challenge
    )


def confirm_push_result_from_domain(
    response: rpc_domain.ConfirmPushResponse,
) -> ConfirmPushResult:
    del response
    return ConfirmPushResult()


def clear_push_params_to_domain(params: ClearPushParams) -> rpc_domain.ClearPushRequest:
    del params
    return rpc_domain.ClearPushRequest()


def clear_push_result_from_domain(
    response: rpc_domain.ClearPushResponse,
) -> ClearPushResult:
    del response
    return ClearPushResult()


def ack_params_to_domain(params: AckParams) -> rpc_domain.AckRequest:
    return rpc_domain.AckRequest(event_id=params.event_id, is_seen=params.is_seen)


def ack_result_from_domain(response: rpc_domain.AckResponse) -> AckResult:
    return AckResult(ok=response.ok)


def attachment_from_domain(attachment: media.Attachment) -> AttachmentWire:
    return AttachmentWire(
        id=attachment.id,
        name=attachment.name,
        mime_type=attachment.mime_type,
        size_bytes=attachment.size_bytes,
        inline_image=attachment.inline_image,
    )


def get_attachment_params_to_domain(
    params: GetAttachmentParams,
) -> rpc_domain.GetAttachmentRequest:
    return rpc_domain.GetAttachmentRequest(id=params.id, offset=params.offset)


def get_attachment_result_from_domain(
    response: rpc_domain.GetAttachmentResponse,
) -> GetAttachmentResult:
    return GetAttachmentResult(
        data=response.data,
        file_sha256=response.file_sha256,
    )


def staged_files(items: list[UploadWire]) -> list[rpc_domain.StagedFile]:
    files: list[rpc_domain.StagedFile] = []
    for item in items:
        if item.sha256 is None:
            msg = "invalid staged attachment"
            raise rpc_domain.InvalidParamsError(msg)
        files.append(rpc_domain.StagedFile(item.size_bytes, item.sha256))
    return files


def inline_files(items: list[UploadWire], data: bytes) -> tuple[bytes, ...]:
    ends = list(itertools.accumulate((item.size_bytes for item in items), initial=0))
    if ends[-1] != len(data):
        msg = "attachment sizes do not match the data"
        raise rpc_domain.InvalidParamsError(msg)
    return tuple(data[start:end] for start, end in itertools.pairwise(ends))


def send_params_to_domain(
    params: SendParams, files: tuple[bytes, ...] = ()
) -> rpc_domain.SendRequest:
    return rpc_domain.SendRequest(
        conversation_id=params.conversation_id,
        client_message_id=params.client_message_id,
        text=params.text,
        inbox_card_id=params.inbox_card_id,
        attachments=tuple(
            media.Upload(
                item.name, item.mime_type, payload, inline_image=item.inline_image
            )
            for item, payload in zip(params.attachments, files, strict=True)
        ),
        can_show_screen=params.can_show_screen,
        can_control_phone=params.can_control_phone,
        from_live=params.from_live,
        call_context=tuple(
            live_context.SpokenTurn(live_context.Speaker(turn.speaker), turn.text)
            for turn in params.call_context
        ),
        spoken_lines=_spoken_lines_to_domain(params.spoken_lines),
    )


def send_result_from_domain(response: rpc_domain.SendResponse) -> SendResult:
    return SendResult(
        conversation_id=response.conversation_id,
        client_message_id=response.client_message_id,
        deduplicated=response.deduplicated,
        pending=response.pending,
        attachments=[attachment_from_domain(item) for item in response.attachments],
    )


def _spoken_lines_to_domain(
    lines: Iterable[SpokenLineWire],
) -> tuple[talk.SpokenLine, ...]:
    return tuple(
        talk.SpokenLine(
            live_context.Speaker(line.speaker), line.text, is_request=line.is_request
        )
        for line in lines
    )


def spoken_lines_from_domain(lines: Iterable[talk.SpokenLine]) -> list[SpokenLineWire]:
    return [
        SpokenLineWire(
            speaker=WireSpeaker(line.speaker.value),
            text=line.text,
            is_request=line.is_request,
        )
        for line in lines
    ]


def add_spoken_lines_params_to_domain(
    params: AddSpokenLinesParams,
) -> rpc_domain.AddSpokenLinesRequest:
    return rpc_domain.AddSpokenLinesRequest(
        params.conversation_id, _spoken_lines_to_domain(params.lines)
    )


def add_spoken_lines_result_from_domain(
    response: rpc_domain.AddSpokenLinesResponse,
) -> AddSpokenLinesResult:
    return AddSpokenLinesResult(added=response.added)


def cancel_queued_params_to_domain(
    params: CancelQueuedParams,
) -> rpc_domain.CancelQueuedRequest:
    return rpc_domain.CancelQueuedRequest(
        params.conversation_id, params.client_message_id
    )


def cancel_queued_result_from_domain(
    response: rpc_domain.CancelQueuedResponse,
) -> CancelQueuedResult:
    return CancelQueuedResult(cancelled=response.cancelled)


def stop_params_to_domain(params: StopParams) -> rpc_domain.StopRequest:
    return rpc_domain.StopRequest(conversation_id=params.conversation_id)


def stop_result_from_domain(response: rpc_domain.StopResponse) -> StopResult:
    return StopResult(
        conversation_id=response.conversation_id,
        stopped=response.stopped,
    )


def sync_params_to_domain(params: SyncParams) -> rpc_domain.SyncRequest:
    return rpc_domain.SyncRequest(
        inbox_revision=params.inbox_revision,
        conversation_cursor=params.conversation_cursor,
        known_prompt_ids=tuple(params.known_prompt_ids),
        continuation=params.continuation,
    )


def _conversation_summary_from_domain(
    summary: rpc_domain.ConversationSummary,
) -> ConversationSummaryWire:
    return ConversationSummaryWire(
        conversation_id=summary.conversation_id,
        title=summary.title,
        emoji=summary.emoji,
        title_source=(
            WireTitleSource(summary.title_source.value)
            if summary.title_source is not None
            else None
        ),
        latest_message_id=summary.latest_message_id,
        latest_message_preview=summary.latest_message_preview,
        last_read_message_id=summary.last_read_message_id,
        created_at_ms=summary.created_at_ms,
        updated_at_ms=summary.updated_at_ms,
    )


def pending_prompt_from_domain(
    prompt: rpc_domain.PendingPrompt,
) -> PromptEventParams:
    question = (
        QuestionPromptWire(
            question=prompt.question.question,
            choices=[
                PromptChoiceWire(
                    label=choice.label,
                    recommended=choice.recommended,
                )
                for choice in prompt.question.choices
            ],
            multi_select=prompt.question.multi_select,
            allow_free_text=prompt.question.allow_free_text,
            allow_skip=prompt.question.allow_skip,
        )
        if prompt.question is not None
        else None
    )
    approval = (
        ApprovalPromptWire(
            command=prompt.approval.command,
            reason=prompt.approval.reason,
            actions=[
                ApprovalActionWire(
                    label=action.label,
                    choice=action.choice,
                    style=WirePromptActionStyle(action.style.value),
                )
                for action in prompt.approval.actions
            ],
            smart_denied=prompt.approval.smart_denied,
            timeout_seconds=prompt.approval.timeout_seconds,
        )
        if prompt.approval is not None
        else None
    )
    return PromptEventParams(
        prompt_id=prompt.prompt_id,
        conversation_id=prompt.conversation_id,
        kind=WirePromptKind(prompt.kind.value),
        timestamp_ms=prompt.timestamp_ms,
        question=question,
        approval=approval,
        model_picker=_model_picker_from_domain(prompt.model_picker),
        choice_picker=_choice_picker_from_domain(prompt.choice_picker),
        slash_confirm=_slash_confirm_from_domain(prompt.slash_confirm),
    )


def _model_picker_from_domain(
    picker: rpc_domain.ModelPickerPrompt | None,
) -> ModelPickerPromptWire | None:
    if picker is None:
        return None
    return ModelPickerPromptWire(
        current_model=picker.current_model,
        current_provider=picker.current_provider,
        current_provider_name=picker.current_provider_name,
        providers=[
            ModelPickerProviderWire(
                slug=provider.slug,
                name=provider.name,
                is_current=provider.is_current,
                total_models=provider.total_models,
                plan_line=provider.plan_line,
                models=[
                    ModelPickerModelWire(
                        model_id=model.model_id,
                        label=model.label,
                        is_current=model.is_current,
                        usage_badge=model.usage_badge,
                    )
                    for model in provider.models
                ],
            )
            for provider in picker.providers
        ],
        timeout_seconds=picker.timeout_seconds,
    )


def _choice_picker_from_domain(
    picker: rpc_domain.ChoicePickerPrompt | None,
) -> ChoicePickerPromptWire | None:
    if picker is None:
        return None
    return ChoicePickerPromptWire(
        title=picker.title,
        subtitle=picker.subtitle,
        choices=[
            ChoicePickerOptionWire(
                value=option.value,
                label=option.label,
                is_current=option.is_current,
            )
            for option in picker.choices
        ],
        allow_cancel=picker.allow_cancel,
        is_offer=picker.is_offer,
        timeout_seconds=picker.timeout_seconds,
    )


def _slash_confirm_from_domain(
    confirm: rpc_domain.SlashConfirmPrompt | None,
) -> SlashConfirmPromptWire | None:
    if confirm is None:
        return None
    return SlashConfirmPromptWire(
        title=confirm.title,
        message=confirm.message,
        actions=[
            SlashConfirmActionWire(
                label=action.label,
                choice=action.choice,
                style=WirePromptActionStyle(action.style.value),
            )
            for action in confirm.actions
        ],
        timeout_seconds=confirm.timeout_seconds,
    )


def inbox_card_from_domain(card: rpc_domain.InboxCard) -> InboxCardWire:
    return InboxCardWire(
        card_id=card.card_id,
        title=card.title,
        content=card.content,
        created_at_ms=card.created_at_ms,
        is_read=card.is_read,
        conversation_id=card.conversation_id,
    )


def sync_result_from_domain(response: rpc_domain.SyncResponse) -> SyncResult:
    return SyncResult(
        conversation_cursor=response.conversation_cursor,
        inbox_revision=response.inbox_revision,
        reset_conversations=response.reset_conversations,
        continuation=response.continuation,
        deleted_conversation_ids=list(response.deleted_conversation_ids),
        closed_prompt_ids=list(response.closed_prompt_ids),
        inbox_prefix=response.inbox_prefix,
        conversations=[
            _conversation_summary_from_domain(item) for item in response.conversations
        ],
        prompts=[pending_prompt_from_domain(item) for item in response.prompts],
        inbox=[inbox_card_from_domain(card) for card in response.inbox],
    )


def read_inbox_params_to_domain(params: ReadInboxParams) -> rpc_domain.ReadInboxRequest:
    return rpc_domain.ReadInboxRequest(through_id=params.through_id)


def read_inbox_result_from_domain(
    response: rpc_domain.ReadInboxResponse,
) -> ReadInboxResult:
    return ReadInboxResult(through_id=response.through_id)


def read_conversation_params_to_domain(
    params: ReadConversationParams,
) -> rpc_domain.ReadConversationRequest:
    return rpc_domain.ReadConversationRequest(params.conversation_id, params.through_id)


def read_conversation_result_from_domain(
    response: rpc_domain.ReadConversationResponse,
) -> ReadConversationResult:
    return ReadConversationResult(
        conversation_id=response.conversation_id, through_id=response.through_id
    )


def respond_params_to_domain(params: RespondParams) -> rpc_domain.RespondRequest:
    return rpc_domain.RespondRequest(
        prompt_id=params.prompt_id,
        conversation_id=params.conversation_id,
        choice=params.choice,
        choices=tuple(params.choices) if params.choices is not None else None,
        provider=params.provider,
        text=params.text,
        skip=params.skip,
        cancel=params.cancel,
    )


def respond_result_from_domain(response: rpc_domain.RespondResponse) -> RespondResult:
    return RespondResult(
        prompt_id=response.prompt_id,
        conversation_id=response.conversation_id,
        accepted=response.accepted,
        reason=WirePromptCloseReason(response.reason.value),
    )


def commands_params_to_domain(params: CommandsParams) -> rpc_domain.CommandsRequest:
    del params
    return rpc_domain.CommandsRequest()


def commands_result_from_domain(
    response: rpc_domain.CommandsResponse,
) -> CommandsResult:
    return CommandsResult(
        commands=[
            SlashCommandWire(
                name=command.name,
                description=command.description,
                aliases=list(command.aliases),
                args_hint=command.args_hint,
                category=command.category,
                subcommands=list(command.subcommands),
            )
            for command in response.commands
        ],
    )


def share_screen_params_to_domain(
    params: ShareScreenParams,
) -> rpc_domain.ShareScreenRequest:
    answer: screen_domain.Answer
    match params.data, params.elements, params.error:
        case None, None, WireScreenError(value=reason):
            answer = screen_domain.Failure(screen_domain.FailureReason(reason))
        case (None, None, None) | (_, _, WireScreenError()):
            msg = "either error alone or a picture and/or elements is required"
            raise rpc_domain.InvalidParamsError(msg)
        case picture, elements, None:
            jpeg = _checked_jpeg(picture) if picture is not None else None
            answer = screen_domain.Capture(params.app, jpeg, elements)
    return rpc_domain.ShareScreenRequest(params.request_id, answer)


def _checked_jpeg(picture: bytes) -> bytes:
    if not screen_jpeg.is_jpeg(picture):
        msg = "image must be a JPEG"
        raise rpc_domain.InvalidParamsError(msg)
    return picture


def phone_action_from_domain(action: phone_domain.Action) -> PhoneActionWire:
    match action:
        case phone_domain.OpenApp():
            wire = PhoneActionWire(kind=WirePhoneActionKind.OPEN_APP, app=action.app)
        case phone_domain.OpenLink():
            wire = PhoneActionWire(kind=WirePhoneActionKind.OPEN_LINK, link=action.link)
        case phone_domain.TapElement():
            wire = PhoneActionWire(
                kind=WirePhoneActionKind.TAP,
                element=action.element,
                gesture=WireTapGesture(action.gesture.value),
            )
        case phone_domain.TapPoint():
            wire = PhoneActionWire(
                kind=WirePhoneActionKind.TAP,
                x=action.point.x,
                y=action.point.y,
                gesture=WireTapGesture(action.gesture.value),
            )
        case phone_domain.TypeText():
            wire = PhoneActionWire(
                kind=WirePhoneActionKind.TYPE,
                text=action.text,
                element=action.element,
                replace=action.replace,
                submit=action.submit,
            )
        case phone_domain.Scroll():
            wire = PhoneActionWire(
                kind=WirePhoneActionKind.SCROLL,
                direction=WireScrollDirection(action.direction.value),
                element=action.element,
            )
        case phone_domain.Swipe():
            wire = PhoneActionWire(
                kind=WirePhoneActionKind.SWIPE,
                x=action.start.x,
                y=action.start.y,
                to_x=action.end.x,
                to_y=action.end.y,
                hold=action.hold,
            )
        case phone_domain.PressKey():
            wire = PhoneActionWire(
                kind=WirePhoneActionKind.PRESS_KEY, key=WirePhoneKey(action.key.value)
            )
        case phone_domain.Perform():
            wire = PhoneActionWire(
                kind=WirePhoneActionKind.PERFORM,
                element=action.element,
                name=action.name,
                value=action.value,
            )
    return wire


def report_phone_action_params_to_domain(
    params: ReportPhoneActionParams,
) -> rpc_domain.ReportPhoneActionRequest:
    return rpc_domain.ReportPhoneActionRequest(
        request_id=params.request_id,
        report=phone_domain.Report(
            app=params.app,
            target=params.target,
            elements=params.elements,
            error=(
                phone_domain.PhoneError(params.error.value)
                if params.error is not None
                else None
            ),
            detail=params.detail,
        ),
    )


def start_live_params_to_domain(
    params: StartLiveParams,
) -> rpc_domain.StartLiveRequest:
    return rpc_domain.StartLiveRequest(
        conversation_id=params.conversation_id,
        offer_sdp=params.offer_sdp,
        voice=params.voice,
        language=params.language,
        time_zone=params.time_zone,
        agent_name=params.agent_name,
    )


def start_live_result_from_domain(
    response: rpc_domain.StartLiveResponse,
) -> StartLiveResult:
    return StartLiveResult(call_id=response.call_id, answer_sdp=response.answer_sdp)


def live_status_params_to_domain(
    params: LiveStatusParams,
) -> rpc_domain.LiveStatusRequest:
    del params
    return rpc_domain.LiveStatusRequest()


def live_status_result_from_domain(
    response: rpc_domain.LiveStatusResponse,
) -> LiveStatusResult:
    return LiveStatusResult(
        is_signed_in=response.is_signed_in,
        voices=list(response.voices),
        default_voice=response.default_voice,
    )


def rename_params_to_domain(params: RenameParams) -> rpc_domain.RenameRequest:
    return rpc_domain.RenameRequest(
        conversation_id=params.conversation_id,
        title=params.title,
    )


def rename_result_from_domain(response: rpc_domain.RenameResponse) -> RenameResult:
    return RenameResult(
        conversation_id=response.conversation_id,
        title=response.title,
        title_source=WireTitleSource(response.title_source.value),
    )


def delete_params_to_domain(params: DeleteParams) -> rpc_domain.DeleteRequest:
    return rpc_domain.DeleteRequest(conversation_id=params.conversation_id)


def delete_result_from_domain(response: rpc_domain.DeleteResponse) -> DeleteResult:
    return DeleteResult(
        conversation_id=response.conversation_id,
        deleted=response.deleted,
    )


def history_params_to_domain(params: HistoryParams) -> rpc_domain.HistoryRequest:
    return rpc_domain.HistoryRequest(
        conversation_id=params.conversation_id,
        after_id=params.after_id,
        before_id=params.before_id,
        limit=params.limit,
        fingerprint=params.fingerprint,
    )


def search_params_to_domain(params: SearchParams) -> rpc_domain.SearchRequest:
    return rpc_domain.SearchRequest(query=params.query, before_id=params.before_id)


def search_result_from_domain(response: rpc_domain.SearchResponse) -> SearchResult:
    return SearchResult(
        matches=[
            ConversationMatchWire(
                conversation_id=match.conversation_id,
                message_id=match.message_id,
                role=WireMessageRole(match.role.value),
                timestamp_ms=match.timestamp_ms,
                match_count=match.match_count,
                snippet=[
                    SnippetPartWire(text=part.text, matched=part.matched)
                    for part in match.snippet
                ],
            )
            for match in response.matches
        ],
        has_more=response.has_more,
    )


def completed_activity(
    steps: tuple[activity.ActivityStep, ...] | None,
) -> CompletedActivityWire | None:
    if steps is None:
        return None
    return CompletedActivityWire(
        steps=[_activity_step_from_domain(step) for step in steps]
    )


def _activity_step_from_domain(
    step: rpc_domain.ActivityStep | activity.ActivityStep,
) -> ActivityStepWire:
    return ActivityStepWire(
        step_id=step.step_id,
        kind=WireStepKind(step.kind.value),
        status=WireStepStatus(step.status.value),
        timestamp_ms=step.timestamp_ms,
        duration_ms=step.duration_ms,
        text=step.text,
        tool_name=step.tool_name,
        arguments=step.arguments,
        result=step.result,
        error=step.error,
    )


def _history_message_from_domain(
    message: rpc_domain.HistoryMessage,
) -> HistoryMessageWire:
    return HistoryMessageWire(
        message_id=message.message_id,
        role=WireMessageRole(message.role.value),
        content=message.content,
        timestamp_ms=message.timestamp_ms,
        client_message_id=message.client_message_id,
        merged_client_message_ids=list(message.merged_client_message_ids),
        steering_lines=list(message.steering_lines),
        spoken_lines=spoken_lines_from_domain(message.spoken_lines),
        steps=[_activity_step_from_domain(step) for step in message.steps],
        attachments=[attachment_from_domain(item) for item in message.attachments],
    )


def history_result_from_domain(response: rpc_domain.HistoryResponse) -> HistoryResult:
    return HistoryResult(
        conversation_id=response.conversation_id,
        messages=[
            _history_message_from_domain(message) for message in response.messages
        ],
        has_more=response.has_more,
        unchanged=response.unchanged,
        fingerprint=response.fingerprint,
    )


def look_at_screen_params_to_domain(
    params: LookAtScreenParams,
) -> rpc_domain.LookAtScreenRequest:
    return rpc_domain.LookAtScreenRequest(
        jpeg=_checked_jpeg(params.data),
        question=params.question,
        agent_name=params.agent_name,
    )


def look_at_screen_result_from_domain(
    response: rpc_domain.LookAtScreenResponse,
) -> LookAtScreenResult:
    return LookAtScreenResult(text=response.text)


def check_telling_params_to_domain(
    params: CheckTellingParams,
) -> rpc_domain.CheckTellingRequest:
    said = tuple(
        live_domain.SaidLine(
            live_context.Speaker(line.speaker), line.text, is_cut_off=line.cut_off
        )
        for line in params.said
    )
    return rpc_domain.CheckTellingRequest(
        live_domain.Telling(params.text, said, is_summary=params.is_summary)
    )


def check_telling_result_from_domain(
    response: rpc_domain.CheckTellingResponse,
) -> CheckTellingResult:
    return CheckTellingResult(is_told=response.is_told)
