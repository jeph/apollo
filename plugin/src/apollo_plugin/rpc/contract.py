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


HELLO = Method("hello", wire.HelloParams, wire.HelloResult)
PAIR = Method("pair", wire.PairParams, wire.PairResult)
BEGIN_PUSH = Method("begin_push", wire.BeginPushParams, wire.BeginPushResult)
CONFIRM_PUSH = Method("confirm_push", wire.ConfirmPushParams, wire.ConfirmPushResult)
CLEAR_PUSH = Method("clear_push", wire.ClearPushParams, wire.ClearPushResult)
ACK = Method("ack", wire.AckParams, wire.AckResult)
UPLOAD_OFFSET = Method(
    "upload_offset", wire.UploadOffsetParams, wire.UploadOffsetResult
)
UPLOAD_CHUNK = Method("upload_chunk", wire.UploadChunkParams, wire.UploadChunkResult)
SEND = Method("send", wire.SendParams, wire.SendResult)
GET_ATTACHMENT = Method(
    "get_attachment", wire.GetAttachmentParams, wire.GetAttachmentResult
)
CANCEL_QUEUED = Method(
    "cancel_queued", wire.CancelQueuedParams, wire.CancelQueuedResult
)
ADD_SPOKEN_LINES = Method(
    "add_spoken_lines",
    wire.AddSpokenLinesParams,
    wire.AddSpokenLinesResult,
)
STOP = Method("stop", wire.StopParams, wire.StopResult)
SYNC = Method("sync", wire.SyncParams, wire.SyncResult)
READ_INBOX = Method("read_inbox", wire.ReadInboxParams, wire.ReadInboxResult)
READ_CONVERSATION = Method(
    "read_conversation",
    wire.ReadConversationParams,
    wire.ReadConversationResult,
)
RENAME = Method("rename", wire.RenameParams, wire.RenameResult)
DELETE = Method("delete", wire.DeleteParams, wire.DeleteResult)
HISTORY = Method("history", wire.HistoryParams, wire.HistoryResult)
SEARCH = Method("search", wire.SearchParams, wire.SearchResult)
RESPOND = Method("respond", wire.RespondParams, wire.RespondResult)
COMMANDS = Method("commands", wire.CommandsParams, wire.CommandsResult)
SHARE_SCREEN = Method("share_screen", wire.ShareScreenParams, wire.ShareScreenResult)
REPORT_ANDROID_ACTION = Method(
    "report_android_action",
    wire.ReportAndroidActionParams,
    wire.ReportAndroidActionResult,
)
START_LIVE = Method("start_live", wire.StartLiveParams, wire.StartLiveResult)
START_PILOT = Method("start_pilot", wire.StartPilotParams, wire.StartPilotResult)
LIVE_STATUS = Method("live_status", wire.LiveStatusParams, wire.LiveStatusResult)
CHECK_TELLING = Method(
    "check_telling", wire.CheckTellingParams, wire.CheckTellingResult
)
VISIBILITY = Method("visibility", wire.VisibilityParams, wire.VisibilityResult)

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
    REPORT_ANDROID_ACTION,
    START_LIVE,
    START_PILOT,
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
    domain.EVENT_NOTICE_SEEN: wire.NoticeSeenEventParams,
    domain.EVENT_PROMPT: wire.PromptEventParams,
    domain.EVENT_PROMPT_CLOSED: wire.PromptClosedEventParams,
    domain.EVENT_SCREEN_REQUEST: wire.ScreenRequestEventParams,
    domain.EVENT_ANDROID_ACTION: wire.AndroidActionEventParams,
    domain.EVENT_SYNCED: wire.SyncedEventParams,
}
