from __future__ import annotations

import enum
import itertools
import json
from typing import TYPE_CHECKING, Annotated, TypeAlias, TypeVar

import pydantic

from apollo_plugin.android_control import domain as android_domain
from apollo_plugin.chat import attachments as media
from apollo_plugin.chat import domain as chat_domain
from apollo_plugin.chat import talk
from apollo_plugin.live import call_context as live_context
from apollo_plugin.live import domain as live_domain
from apollo_plugin.noise import domain as noise_domain
from apollo_plugin.rpc import domain as rpc_domain
from apollo_plugin.screen import domain as screen_domain
from apollo_plugin.screen import jpeg as screen_jpeg
from apollo_plugin.shared import device_platform, schema, validation

if TYPE_CHECKING:
    from collections.abc import Iterable

PAGE_BUDGET = noise_domain.DEFAULT_MAX_MESSAGE_BYTES - 1024

_InboxCardId: TypeAlias = Annotated[int, schema.POSITIVE_ROW_ID]
_MessageId: TypeAlias = Annotated[int, schema.POSITIVE_ROW_ID]
_EventId: TypeAlias = Annotated[str, pydantic.Field(min_length=1, max_length=128)]
_PushNonce: TypeAlias = Annotated[
    str, pydantic.Field(pattern="^[A-Za-z0-9_-]{42}[AEIMQUYcgkosw048]$", repr=False)
]


_Item = TypeVar("_Item")
_OmitEmptyList: TypeAlias = Annotated[
    list[_Item],
    pydantic.Field(
        default_factory=list,
        exclude_if=lambda value: not value,
        json_schema_extra={"minItems": 1},
    ),
]
_OmitNone: TypeAlias = Annotated[
    _Item | None, pydantic.Field(exclude_if=lambda value: value is None)
]
_OmitFalse: TypeAlias = Annotated[
    bool, pydantic.Field(exclude_if=lambda value: not value)
]


class ApolloWireModel(pydantic.BaseModel):
    model_config = pydantic.ConfigDict(
        strict=True,
        json_schema_serialization_defaults_required=True,
    )


_WireT = TypeVar("_WireT", bound=ApolloWireModel)


def from_domain(model: type[_WireT], value: object) -> _WireT:
    with validation.hidden_input():
        return model.model_validate(value, strict=False, from_attributes=True)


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


class WireConversationAction(enum.StrEnum):
    UPDATED = "updated"
    DELETED = "deleted"


class WireSpeaker(enum.StrEnum):
    USER = "user"
    VOICE = "voice"


class WireDevicePlatform(enum.StrEnum):
    ANDROID = "android"
    MACOS = "macos"
    WINDOWS = "windows"


class WireStepKind(enum.StrEnum):
    THOUGHT = "thought"
    TOOL = "tool"
    STATUS = "status"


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


class WireScreenError(enum.StrEnum):
    CLOSED = "closed"
    DENIED = "denied"
    BLOCKED = "blocked"
    FAILED = "failed"


class WireAndroidActionKind(enum.StrEnum):
    OPEN_APP = "open_app"
    OPEN_LINK = "open_link"
    TAP = "tap"
    TYPE = "type"
    SCROLL = "scroll"
    SWIPE = "swipe"
    PINCH = "pinch"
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


class WireAndroidKey(enum.StrEnum):
    BACK = "back"
    HOME = "home"
    RECENTS = "recents"
    ENTER = "enter"
    NOTIFICATIONS = "notifications"
    QUICK_SETTINGS = "quick_settings"


class WireAndroidControlError(enum.StrEnum):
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
    other_conversation_ids: _OmitEmptyList[str]
    previews: list[str]
    screen_conversation_id: _OmitNone[str] = None
    can_control_android: _OmitFalse = False
    telling_conversation_id: _OmitNone[str] = None

    def to_domain(self) -> rpc_domain.SessionVisibility:
        try:
            for item in (self.screen_conversation_id, self.telling_conversation_id):
                if item is not None:
                    chat_domain.validate_conversation_id(item)
            conversation_ids = frozenset(
                chat_domain.validate_conversation_id(item)
                for item in (self.conversation_id, *self.other_conversation_ids)
                if item is not None
            )
            previews = frozenset(
                chat_domain.validate_conversation_id(item) for item in self.previews
            )
        except chat_domain.InvalidChatParamsError as exc:
            raise rpc_domain.InvalidParamsError(exc.details) from exc
        return rpc_domain.SessionVisibility(
            conversation_ids=conversation_ids,
            previews=previews,
            screen_conversation_id=self.screen_conversation_id,
            can_control_android=self.can_control_android,
            telling_conversation_id=self.telling_conversation_id,
        )


class VisibilityResult(ApolloWireModel):
    pass


class SyncPositionWire(ApolloWireModel):
    inbox_revision: int = pydantic.Field(ge=0, le=2**63 - 1)
    conversation_cursor: _OmitNone[str] = pydantic.Field(default=None, max_length=128)


class HelloParams(ApolloWireModel):
    protocol_version: int
    sync_from: _OmitNone[SyncPositionWire] = None


class HelloResult(ApolloWireModel):
    pass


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
    pass


class NoticeSeenEventParams(ApolloWireModel):
    event_id: _EventId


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
    sha256: _OmitNone[_Sha256] = None
    inline_image: bool


class AttachmentWire(ApolloWireModel):
    id: _AttachmentId
    name: str
    mime_type: str
    size_bytes: int = pydantic.Field(gt=0, le=media.MAX_BYTES)
    inline_image: _OmitFalse = False


class GetAttachmentParams(ApolloWireModel):
    model_config = pydantic.ConfigDict(extra="forbid", hide_input_in_errors=True)
    id: _AttachmentId
    offset: _Offset = 0


class GetAttachmentResult(ApolloWireModel):
    data: bytes = pydantic.Field(max_length=media.CHUNK_BYTES, repr=False)
    file_sha256: _OmitNone[_Sha256] = None


class SpokenTurnWire(ApolloWireModel):
    speaker: WireSpeaker = pydantic.Field(strict=False)
    text: str = pydantic.Field(min_length=1, max_length=live_context.MAX_TURN_LENGTH)


class SpokenLineWire(ApolloWireModel):
    speaker: WireSpeaker = pydantic.Field(strict=False)
    text: str = pydantic.Field(min_length=1)
    is_request: _OmitFalse = False


class SendParams(ApolloWireModel):
    model_config = pydantic.ConfigDict(hide_input_in_errors=True)
    conversation_id: str
    client_message_id: str
    text: str
    inbox_card_id: _OmitNone[_InboxCardId] = None
    attachments: _OmitEmptyList[UploadWire] = pydantic.Field(max_length=media.MAX_COUNT)
    data: _OmitNone[bytes] = pydantic.Field(
        default=None, max_length=media.CHUNK_BYTES, repr=False
    )
    screen_platform: _OmitNone[WireDevicePlatform] = pydantic.Field(
        default=None, strict=False
    )
    can_control_android: _OmitFalse = False
    from_live: _OmitFalse = False
    was_typed: _OmitFalse = False
    call_context: _OmitEmptyList[SpokenTurnWire] = pydantic.Field(
        max_length=live_context.MAX_TURNS
    )
    spoken_lines: _OmitEmptyList[SpokenLineWire] = pydantic.Field(
        max_length=talk.MAX_LINES
    )


class SendResult(ApolloWireModel):
    deduplicated: bool
    pending: _OmitFalse = False
    attachments: _OmitEmptyList[AttachmentWire]


class AddSpokenLinesParams(ApolloWireModel):
    model_config = pydantic.ConfigDict(hide_input_in_errors=True)
    conversation_id: str
    lines: list[SpokenLineWire] = pydantic.Field(
        min_length=1, max_length=talk.MAX_LINES
    )
    client_message_id: _OmitNone[str] = None


class AddSpokenLinesResult(ApolloWireModel):
    message_id: _OmitNone[int] = None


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
    stopped: bool


class ConversationSummaryWire(ApolloWireModel):
    conversation_id: str
    title: str | None = None
    emoji: _OmitNone[str] = None
    latest_message_id: int
    latest_message_preview: str
    last_read_message_id: _OmitNone[_MessageId] = None
    updated_at_ms: int


class SyncParams(SyncPositionWire):
    known_prompt_ids: list[str] = pydantic.Field(default_factory=list)
    continuation: _OmitNone[int] = pydantic.Field(default=None, gt=0)


class PromptChoiceWire(ApolloWireModel):
    label: str
    recommended: bool = False


class QuestionPromptWire(ApolloWireModel):
    question: str
    choices: list[PromptChoiceWire] = pydantic.Field(default_factory=list)
    multi_select: bool = False


class ApprovalActionWire(ApolloWireModel):
    label: str
    choice: str
    style: WirePromptActionStyle


class ApprovalPromptWire(ApolloWireModel):
    command: str
    reason: str | None = None
    actions: list[ApprovalActionWire]
    timeout_seconds: int | None = None


class ModelPickerModelWire(ApolloWireModel):
    model_id: str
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
    current_provider_name: str | None = None
    providers: list[ModelPickerProviderWire] = pydantic.Field(default_factory=list)


class ChoicePickerOptionWire(ApolloWireModel):
    value: str
    label: str
    is_current: bool = False


class ChoicePickerPromptWire(ApolloWireModel):
    title: str
    subtitle: str | None = None
    choices: list[ChoicePickerOptionWire] = pydantic.Field(default_factory=list)
    is_offer: bool = False


class SlashConfirmActionWire(ApolloWireModel):
    label: str
    choice: str
    style: WirePromptActionStyle


class SlashConfirmPromptWire(ApolloWireModel):
    title: str
    message: str
    actions: list[SlashConfirmActionWire]


class _AcknowledgableEvent(ApolloWireModel):
    event_id: _OmitNone[_EventId] = None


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
    pass


class CommandsParams(ApolloWireModel):
    pass


class SlashCommandWire(ApolloWireModel):
    name: str
    description: str
    aliases: list[str] = pydantic.Field(default_factory=list)
    args_hint: str | None = None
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


class ShareScreenParams(ApolloWireModel):
    model_config = pydantic.ConfigDict(extra="forbid", hide_input_in_errors=True)
    request_id: str
    app: _OmitNone[str] = None
    data: _OmitNone[bytes] = pydantic.Field(
        default=None, min_length=1, max_length=screen_domain.MAX_JPEG_BYTES, repr=False
    )
    elements: _OmitNone[_Elements] = pydantic.Field(default=None, repr=False)
    error: _OmitNone[WireScreenError] = pydantic.Field(default=None, strict=False)


class ShareScreenResult(ApolloWireModel):
    pass


class AndroidActionWire(ApolloWireModel):
    kind: WireAndroidActionKind
    app: _OmitNone[str] = None
    link: _OmitNone[str] = None
    element: _OmitNone[int] = None
    x: _OmitNone[int] = None
    y: _OmitNone[int] = None
    gesture: _OmitNone[WireTapGesture] = None
    text: _OmitNone[str] = pydantic.Field(default=None, repr=False)
    replace: _OmitNone[bool] = None
    submit: _OmitNone[bool] = None
    direction: _OmitNone[WireScrollDirection] = None
    to_x: _OmitNone[int] = None
    to_y: _OmitNone[int] = None
    hold: _OmitNone[bool] = None
    scale_percent: _OmitNone[int] = None
    rotation: _OmitNone[int] = None
    key: _OmitNone[WireAndroidKey] = None
    name: _OmitNone[str] = None
    value: _OmitNone[str] = pydantic.Field(default=None, repr=False)


class AndroidActionEventParams(ApolloWireModel):
    request_id: str
    conversation_id: str
    action: AndroidActionWire


class ReportAndroidActionParams(ApolloWireModel):
    model_config = pydantic.ConfigDict(extra="forbid", hide_input_in_errors=True)
    request_id: str
    app: _OmitNone[str] = None
    target: _OmitNone[str] = pydantic.Field(default=None, max_length=200)
    elements: _OmitNone[_Elements] = pydantic.Field(default=None, repr=False)
    error: _OmitNone[WireAndroidControlError] = pydantic.Field(
        default=None, strict=False
    )
    detail: _OmitNone[str] = pydantic.Field(default=None, max_length=500)


class ReportAndroidActionResult(ApolloWireModel):
    pass


_AgentName: TypeAlias = Annotated[
    str,
    pydantic.Field(
        max_length=live_domain.MAX_AGENT_NAME_LENGTH,
        pattern=live_domain.AGENT_NAME_PATTERN,
    ),
]


class StartLiveParams(ApolloWireModel):
    model_config = pydantic.ConfigDict(extra="forbid", hide_input_in_errors=True)
    offer_sdp: str = pydantic.Field(
        min_length=1, max_length=live_domain.MAX_SDP_LENGTH, repr=False
    )
    voice: _OmitNone[str] = pydantic.Field(
        default=None, pattern=live_domain.VOICE_PATTERN
    )
    language: str = pydantic.Field(max_length=live_domain.MAX_LOCALITY_LENGTH)
    time_zone: _OmitNone[str] = pydantic.Field(
        default=None, max_length=live_domain.MAX_LOCALITY_LENGTH
    )
    agent_name: _AgentName
    conversation_id: _OmitNone[str] = None


class StartLiveResult(ApolloWireModel):
    answer_sdp: str = pydantic.Field(repr=False)


_PictureLength: TypeAlias = Annotated[
    int,
    pydantic.Field(
        ge=live_domain.MIN_PICTURE_LENGTH, le=live_domain.MAX_PICTURE_LENGTH
    ),
]


class StartPilotParams(ApolloWireModel):
    model_config = pydantic.ConfigDict(extra="forbid", hide_input_in_errors=True)
    offer_sdp: str = pydantic.Field(
        min_length=1, max_length=live_domain.MAX_SDP_LENGTH, repr=False
    )
    platform: WireDevicePlatform = pydantic.Field(strict=False)
    width: _PictureLength
    height: _PictureLength
    language: str = pydantic.Field(max_length=live_domain.MAX_LOCALITY_LENGTH)
    time_zone: _OmitNone[str] = pydantic.Field(
        default=None, max_length=live_domain.MAX_LOCALITY_LENGTH
    )
    agent_name: _AgentName
    conversation_id: _OmitNone[str] = None


class StartPilotResult(ApolloWireModel):
    answer_sdp: str = pydantic.Field(repr=False)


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
    cut_off: _OmitFalse = False


class CheckTellingParams(ApolloWireModel):
    model_config = pydantic.ConfigDict(extra="forbid", hide_input_in_errors=True)
    text: str = pydantic.Field(
        min_length=1, max_length=live_domain.MAX_TOLD_TEXT_LENGTH, repr=False
    )
    is_summary: _OmitFalse = False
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
    continuation: _OmitNone[int] = None
    deleted_conversation_ids: list[str]
    closed_prompt_ids: list[str]
    inbox_prefix: _OmitNone[str] = None
    conversations: list[ConversationSummaryWire]
    prompts: list[PromptEventParams] = pydantic.Field(default_factory=list)
    inbox: list[InboxCardWire] = pydantic.Field(default_factory=list)


class SyncedEventParams(ApolloWireModel):
    result: SyncResult | None


class ReadInboxParams(ApolloWireModel):
    through_id: _InboxCardId


class ReadInboxResult(ApolloWireModel):
    pass


class ReadConversationParams(ApolloWireModel):
    conversation_id: str
    through_id: _MessageId


class ReadConversationResult(ApolloWireModel):
    pass


class ConversationReadEventParams(ApolloWireModel):
    conversation_id: str
    through_id: _MessageId


class RenameParams(ApolloWireModel):
    conversation_id: str
    title: str


class RenameResult(ApolloWireModel):
    title: str


class DeleteParams(ApolloWireModel):
    conversation_id: str


class DeleteResult(ApolloWireModel):
    pass


class ActivityStepWire(ApolloWireModel):
    step_id: str
    kind: WireStepKind
    status: WireStepStatus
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
    is_unfinished: _OmitFalse = False


class HistoryParams(ApolloWireModel):
    conversation_id: str
    after_id: int | None = None
    before_id: int | None = None
    limit: int
    fingerprint: str | None = None


class HistoryResult(ApolloWireModel):
    messages: list[HistoryMessageWire]
    has_more: bool
    unchanged: bool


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
    has_more: _OmitFalse = False


class TurnEventParams(_AcknowledgableEvent):
    conversation_id: str
    status: WireTurnStatus
    client_message_id: str | None = None
    error: str | None = None


class CompletedActivityWire(ApolloWireModel):
    steps: list[ActivityStepWire]


class MessageEventParams(_AcknowledgableEvent):
    activity: _OmitNone[CompletedActivityWire] = None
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
    is_unfinished: _OmitFalse = False


class SpokenLinesEventParams(ApolloWireModel):
    conversation_id: str
    message_id: int
    lines: list[SpokenLineWire]


class DeltaEventParams(ApolloWireModel):
    conversation_id: str
    delta: str
    reset: bool = False


class StepEventParams(ApolloWireModel):
    conversation_id: str
    step_id: str
    kind: WireStepKind
    status: WireStepStatus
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
    emoji: _OmitNone[str] = None
    title: str | None = None
    latest_message_id: int | None = None
    updated_at_ms: int | None = None


class RpcErrorData(ApolloWireModel):
    reason: str
    details: str
    protocol_version: _OmitNone[int] = None
    resets_at_ms: _OmitNone[int] = None
    provider_message: _OmitNone[str] = pydantic.Field(
        default=None, max_length=live_domain.MAX_PROVIDER_MESSAGE_LENGTH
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
        screen_platform=(
            None
            if params.screen_platform is None
            else device_platform.DevicePlatform(params.screen_platform)
        ),
        can_control_android=params.can_control_android,
        from_live=params.from_live,
        was_typed=params.was_typed,
        call_context=tuple(
            live_context.SpokenTurn(live_context.Speaker(turn.speaker), turn.text)
            for turn in params.call_context
        ),
        spoken_lines=_spoken_lines_to_domain(params.spoken_lines),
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


def add_spoken_lines_params_to_domain(
    params: AddSpokenLinesParams,
) -> rpc_domain.AddSpokenLinesRequest:
    return rpc_domain.AddSpokenLinesRequest(
        params.conversation_id,
        _spoken_lines_to_domain(params.lines),
        client_message_id=params.client_message_id,
    )


def sync_params_to_domain(params: SyncParams) -> rpc_domain.SyncRequest:
    return rpc_domain.SyncRequest(
        inbox_revision=params.inbox_revision,
        conversation_cursor=params.conversation_cursor,
        known_prompt_ids=tuple(params.known_prompt_ids),
        continuation=params.continuation,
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


def _finger_gesture_from_domain(
    action: android_domain.Swipe | android_domain.Pinch,
) -> AndroidActionWire:
    if isinstance(action, android_domain.Swipe):
        return AndroidActionWire(
            kind=WireAndroidActionKind.SWIPE,
            x=action.start.x,
            y=action.start.y,
            to_x=action.end.x,
            to_y=action.end.y,
            hold=action.hold,
        )
    return AndroidActionWire(
        kind=WireAndroidActionKind.PINCH,
        element=action.element,
        x=None if action.point is None else action.point.x,
        y=None if action.point is None else action.point.y,
        scale_percent=action.scale_percent,
        rotation=action.rotation,
    )


def android_action_from_domain(action: android_domain.Action) -> AndroidActionWire:
    match action:
        case android_domain.OpenApp():
            wire = AndroidActionWire(
                kind=WireAndroidActionKind.OPEN_APP, app=action.app
            )
        case android_domain.OpenLink():
            wire = AndroidActionWire(
                kind=WireAndroidActionKind.OPEN_LINK, link=action.link
            )
        case android_domain.TapElement():
            wire = AndroidActionWire(
                kind=WireAndroidActionKind.TAP,
                element=action.element,
                gesture=WireTapGesture(action.gesture.value),
            )
        case android_domain.TapPoint():
            wire = AndroidActionWire(
                kind=WireAndroidActionKind.TAP,
                x=action.point.x,
                y=action.point.y,
                gesture=WireTapGesture(action.gesture.value),
            )
        case android_domain.TypeText():
            wire = AndroidActionWire(
                kind=WireAndroidActionKind.TYPE,
                text=action.text,
                element=action.element,
                replace=action.replace,
                submit=action.submit,
            )
        case android_domain.Scroll():
            wire = AndroidActionWire(
                kind=WireAndroidActionKind.SCROLL,
                direction=WireScrollDirection(action.direction.value),
                element=action.element,
            )
        case android_domain.Swipe() | android_domain.Pinch():
            wire = _finger_gesture_from_domain(action)
        case android_domain.PressKey():
            wire = AndroidActionWire(
                kind=WireAndroidActionKind.PRESS_KEY,
                key=WireAndroidKey(action.key.value),
            )
        case android_domain.Perform():
            wire = AndroidActionWire(
                kind=WireAndroidActionKind.PERFORM,
                element=action.element,
                name=action.name,
                value=action.value,
            )
    return wire


def report_android_action_params_to_domain(
    params: ReportAndroidActionParams,
) -> rpc_domain.ReportAndroidActionRequest:
    return rpc_domain.ReportAndroidActionRequest(
        request_id=params.request_id,
        report=android_domain.Report(
            app=params.app,
            target=params.target,
            elements=params.elements,
            error=(
                android_domain.AndroidControlError(params.error.value)
                if params.error is not None
                else None
            ),
            detail=params.detail,
        ),
    )


def start_pilot_params_to_domain(
    params: StartPilotParams,
) -> rpc_domain.StartPilotRequest:
    return rpc_domain.StartPilotRequest(
        offer_sdp=params.offer_sdp,
        platform=device_platform.DevicePlatform(params.platform),
        width=params.width,
        height=params.height,
        language=params.language,
        agent_name=params.agent_name,
        time_zone=params.time_zone,
        conversation_id=params.conversation_id,
    )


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
