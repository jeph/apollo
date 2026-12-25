from __future__ import annotations

import dataclasses
from typing import Generic, TypeVar

from apollo_plugin.rpc import domain
from apollo_plugin.rpc import wire_models as wire

_ParamsT = TypeVar("_ParamsT", bound=wire.ApolloWireModel)
_ResultT = TypeVar("_ResultT", bound=wire.ApolloWireModel)


@dataclasses.dataclass(frozen=True)
class Method(Generic[_ParamsT, _ResultT]):
    name: str
    params: type[_ParamsT]
    result: type[_ResultT]


HELLO = Method(domain.METHOD_HELLO, wire.HelloParams, wire.HelloResult)
PAIR = Method(domain.METHOD_PAIR, wire.PairParams, wire.PairResult)
BEGIN_PUSH = Method(
    domain.METHOD_BEGIN_PUSH, wire.BeginPushParams, wire.BeginPushResult
)
CONFIRM_PUSH = Method(
    domain.METHOD_CONFIRM_PUSH, wire.ConfirmPushParams, wire.ConfirmPushResult
)
CLEAR_PUSH = Method(
    domain.METHOD_CLEAR_PUSH, wire.ClearPushParams, wire.ClearPushResult
)
ACK = Method(domain.METHOD_ACK, wire.AckParams, wire.AckResult)
UPLOAD_OFFSET = Method(
    domain.METHOD_UPLOAD_OFFSET, wire.UploadOffsetParams, wire.UploadOffsetResult
)
UPLOAD_CHUNK = Method(
    domain.METHOD_UPLOAD_CHUNK, wire.UploadChunkParams, wire.UploadChunkResult
)
SEND = Method(domain.METHOD_SEND, wire.SendParams, wire.SendResult)
GET_ATTACHMENT = Method(
    domain.METHOD_GET_ATTACHMENT, wire.GetAttachmentParams, wire.GetAttachmentResult
)
CANCEL_QUEUED = Method(
    domain.METHOD_CANCEL_QUEUED, wire.CancelQueuedParams, wire.CancelQueuedResult
)
ADD_SPOKEN_LINES = Method(
    domain.METHOD_ADD_SPOKEN_LINES,
    wire.AddSpokenLinesParams,
    wire.AddSpokenLinesResult,
)
STOP = Method(domain.METHOD_STOP, wire.StopParams, wire.StopResult)
SYNC = Method(domain.METHOD_SYNC, wire.SyncParams, wire.SyncResult)
READ_INBOX = Method(
    domain.METHOD_READ_INBOX, wire.ReadInboxParams, wire.ReadInboxResult
)
READ_CONVERSATION = Method(
    domain.METHOD_READ_CONVERSATION,
    wire.ReadConversationParams,
    wire.ReadConversationResult,
)
RENAME = Method(domain.METHOD_RENAME, wire.RenameParams, wire.RenameResult)
DELETE = Method(domain.METHOD_DELETE, wire.DeleteParams, wire.DeleteResult)
HISTORY = Method(domain.METHOD_HISTORY, wire.HistoryParams, wire.HistoryResult)
SEARCH = Method(domain.METHOD_SEARCH, wire.SearchParams, wire.SearchResult)
RESPOND = Method(domain.METHOD_RESPOND, wire.RespondParams, wire.RespondResult)
COMMANDS = Method(domain.METHOD_COMMANDS, wire.CommandsParams, wire.CommandsResult)
SHARE_SCREEN = Method(
    domain.METHOD_SHARE_SCREEN, wire.ShareScreenParams, wire.ShareScreenResult
)
REPORT_PHONE_ACTION = Method(
    domain.METHOD_REPORT_PHONE_ACTION,
    wire.ReportPhoneActionParams,
    wire.ReportPhoneActionResult,
)
START_LIVE = Method(
    domain.METHOD_START_LIVE, wire.StartLiveParams, wire.StartLiveResult
)
LOOK_AT_SCREEN = Method(
    domain.METHOD_LOOK_AT_SCREEN, wire.LookAtScreenParams, wire.LookAtScreenResult
)
LIVE_STATUS = Method(
    domain.METHOD_LIVE_STATUS, wire.LiveStatusParams, wire.LiveStatusResult
)
CHECK_TELLING = Method(
    domain.METHOD_CHECK_TELLING, wire.CheckTellingParams, wire.CheckTellingResult
)
VISIBILITY = Method(
    domain.METHOD_VISIBILITY, wire.VisibilityParams, wire.VisibilityResult
)

METHODS = (
    HELLO,
    PAIR,
    BEGIN_PUSH,
    CONFIRM_PUSH,
    CLEAR_PUSH,
    ACK,
    UPLOAD_OFFSET,
    UPLOAD_CHUNK,
    SEND,
    GET_ATTACHMENT,
    CANCEL_QUEUED,
    ADD_SPOKEN_LINES,
    STOP,
    SYNC,
    READ_INBOX,
    READ_CONVERSATION,
    RENAME,
    DELETE,
    HISTORY,
    SEARCH,
    RESPOND,
    COMMANDS,
    SHARE_SCREEN,
    REPORT_PHONE_ACTION,
    START_LIVE,
    LOOK_AT_SCREEN,
    LIVE_STATUS,
    CHECK_TELLING,
)

NOTIFICATIONS = (VISIBILITY,)

EVENTS = {
    domain.EVENT_TURN: wire.TurnEventParams,
    domain.EVENT_MESSAGE: wire.MessageEventParams,
    domain.EVENT_PENDING_MESSAGE: wire.PendingMessageParams,
    domain.EVENT_SPOKEN_LINES: wire.SpokenLinesEventParams,
    domain.EVENT_DELTA: wire.DeltaEventParams,
    domain.EVENT_STEP: wire.StepEventParams,
    domain.EVENT_STEP_DELTA: wire.StepDeltaEventParams,
    domain.EVENT_ACTIVITY: wire.ActivityEventParams,
    domain.EVENT_CONVERSATION: wire.ConversationEventParams,
    domain.EVENT_CONVERSATION_READ: wire.ConversationReadEventParams,
    domain.EVENT_INBOX: wire.InboxCardWire,
    domain.EVENT_PROMPT: wire.PromptEventParams,
    domain.EVENT_PROMPT_CLOSED: wire.PromptClosedEventParams,
    domain.EVENT_SCREEN_REQUEST: wire.ScreenRequestEventParams,
    domain.EVENT_PHONE_ACTION: wire.PhoneActionEventParams,
    domain.EVENT_SYNCED: wire.SyncedEventParams,
}
