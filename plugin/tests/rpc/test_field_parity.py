from __future__ import annotations

import dataclasses
import datetime as dt
import enum
import types
import typing

import pydantic
import pytest

from apollo_plugin.chat import activity, conversations, history, talk
from apollo_plugin.chat import attachments as media
from apollo_plugin.chat import domain as chat_domain
from apollo_plugin.chat import search as chat_search
from apollo_plugin.commands import domain as commands_domain
from apollo_plugin.live import domain as live_domain
from apollo_plugin.prompts import domain as prompts_domain
from apollo_plugin.push import domain as push_domain
from apollo_plugin.relay import domain as relay_domain
from apollo_plugin.relay import wire_models as relay_wire
from apollo_plugin.rpc import domain as rpc_domain
from apollo_plugin.rpc import wire_models
from apollo_plugin.shared import device_platform

_TYPE_CHECKING_IMPORTS = {
    "chat_domain": chat_domain,
    "dt": dt,
    "device_platform": device_platform,
    "live_domain": live_domain,
    "media": media,
    "search": chat_search,
    "talk": talk,
}
_DECISIONS_SENT_AS_TEXT = (
    prompts_domain.ApprovalDecision,
    prompts_domain.SlashConfirmDecision,
)


def _shape(annotation: object, without: frozenset[str] = frozenset()) -> object:
    if isinstance(annotation, type) and not typing.get_args(annotation):
        return _type_shape(annotation, without)
    origin = typing.get_origin(annotation)
    if origin is typing.Annotated:
        return _shape(typing.get_args(annotation)[0], without)
    items = [
        _shape(item, without)
        for item in typing.get_args(annotation)
        if item not in (types.NoneType, ...)
    ]
    if origin in (typing.Union, types.UnionType):
        return ("optional", items)
    if origin in (list, tuple):
        return ("list", items)
    msg = f"unexpected annotation: {annotation}"
    raise TypeError(msg)


def _type_shape(model: type, without: frozenset[str]) -> object:
    if model in _DECISIONS_SENT_AS_TEXT:
        return str
    if issubclass(model, enum.Enum):
        return {member.value for member in model}
    if issubclass(model, pydantic.BaseModel):
        fields = {name: field.annotation for name, field in model.model_fields.items()}
    elif dataclasses.is_dataclass(model):
        fields = typing.get_type_hints(model, localns=_TYPE_CHECKING_IMPORTS)
    else:
        return model
    return {
        name: _shape(field, without)
        for name, field in fields.items()
        if name not in without
    }


class TestFieldParity:
    @pytest.mark.parametrize(
        ("params", "request_type"),
        [
            (wire_models.PairParams, rpc_domain.PairRequest),
            (wire_models.BeginPushParams, rpc_domain.BeginPushRequest),
            (wire_models.ConfirmPushParams, rpc_domain.ConfirmPushRequest),
            (wire_models.ClearPushParams, rpc_domain.ClearPushRequest),
            (wire_models.AckParams, rpc_domain.AckRequest),
            (wire_models.GetAttachmentParams, rpc_domain.GetAttachmentRequest),
            (wire_models.CancelQueuedParams, rpc_domain.CancelQueuedRequest),
            (wire_models.StopParams, rpc_domain.StopRequest),
            (wire_models.ReadInboxParams, rpc_domain.ReadInboxRequest),
            (wire_models.ReadConversationParams, rpc_domain.ReadConversationRequest),
            (wire_models.RenameParams, rpc_domain.RenameRequest),
            (wire_models.DeleteParams, rpc_domain.DeleteRequest),
            (wire_models.HistoryParams, rpc_domain.HistoryRequest),
            (wire_models.SearchParams, rpc_domain.SearchRequest),
            (wire_models.CommandsParams, rpc_domain.CommandsRequest),
            (wire_models.StartLiveParams, rpc_domain.StartLiveRequest),
            (wire_models.StartPilotParams, rpc_domain.StartPilotRequest),
            (wire_models.LiveStatusParams, rpc_domain.LiveStatusRequest),
            (relay_wire.DeviceConnect, relay_domain.DeviceConnectSignal),
            (relay_wire.ChallengeConnect, relay_domain.ChallengeConnectSignal),
        ],
    )
    def test_should_read_every_field_of_a_request(
        self, params: type, request_type: type
    ) -> None:
        assert _shape(params) == _shape(request_type)

    @pytest.mark.parametrize(
        ("result", "response"),
        [
            (wire_models.PairResult, rpc_domain.PairResponse),
            (wire_models.BeginPushResult, rpc_domain.BeginPushResponse),
            (wire_models.GetAttachmentResult, rpc_domain.GetAttachmentResponse),
            (wire_models.SendResult, rpc_domain.SendResponse),
            (wire_models.CancelQueuedResult, rpc_domain.CancelQueuedResponse),
            (wire_models.StopResult, rpc_domain.StopResponse),
            (wire_models.SyncResult, rpc_domain.SyncResponse),
            (wire_models.RenameResult, rpc_domain.RenameResponse),
            (wire_models.HistoryResult, rpc_domain.HistoryResponse),
            (wire_models.SearchResult, rpc_domain.SearchResponse),
            (wire_models.CommandsResult, rpc_domain.CommandsResponse),
            (wire_models.StartLiveResult, rpc_domain.StartLiveResponse),
            (wire_models.StartPilotResult, rpc_domain.StartPilotResponse),
            (wire_models.LiveStatusResult, rpc_domain.LiveStatusResponse),
            (wire_models.CheckTellingResult, rpc_domain.CheckTellingResponse),
        ],
    )
    def test_should_send_every_field_of_an_answer(
        self, result: type, response: type
    ) -> None:
        assert _shape(result, frozenset({"event_id"})) == _shape(response)

    @pytest.mark.parametrize(
        ("params", "filled_separately", "event", "kept_back"),
        [
            (wire_models.TurnEventParams, {"event_id"}, chat_domain.TurnEvent, set()),
            (
                wire_models.MessageEventParams,
                {"event_id", "activity"},
                chat_domain.ChatMessageEvent,
                {"steps", "is_failure", "is_update", "pending_kind"},
            ),
            (wire_models.SpokenLinesEventParams, set(), talk.SpokenLinesEvent, set()),
            (
                wire_models.StepEventParams,
                {"conversation_id"},
                activity.ActivityStep,
                set(),
            ),
            (wire_models.ActivityStepWire, set(), activity.ActivityStep, set()),
            (
                wire_models.ConversationEventParams,
                set(),
                conversations.ConversationEvent,
                set(),
            ),
            (wire_models.InboxCardWire, {"event_id"}, rpc_domain.InboxCard, set()),
            (
                wire_models.PromptEventParams,
                {"event_id"},
                rpc_domain.PendingPrompt,
                set(),
            ),
            (relay_wire.PushParams, set(), push_domain.Push, set()),
            (relay_wire.BeginPushParams, set(), push_domain.BeginPush, set()),
            (relay_wire.ConfirmPushParams, set(), push_domain.ConfirmPush, set()),
        ],
    )
    def test_should_send_every_field_of_an_event(
        self,
        params: type,
        filled_separately: set[str],
        event: type,
        kept_back: set[str],
    ) -> None:
        sent = _shape(params, frozenset(filled_separately))

        assert sent == _shape(event, frozenset(kept_back))

    @pytest.mark.parametrize(
        ("rpc_model", "model", "kept_back"),
        [
            (rpc_domain.PendingPrompt, prompts_domain.ActivePrompt, {"smart_denied"}),
            (rpc_domain.RespondRequest, prompts_domain.RespondPromptRequest, set()),
            (rpc_domain.HistoryRequest, history.HistoryRequest, set()),
            (rpc_domain.SlashCommand, commands_domain.SlashCommand, set()),
        ],
    )
    def test_should_copy_every_field_between_the_rpc_and_feature_models(
        self, rpc_model: type, model: type, kept_back: set[str]
    ) -> None:
        assert _shape(rpc_model) == _shape(model, frozenset(kept_back))


class TestOutgoingValidation:
    def test_should_not_repeat_a_secret_when_an_answer_is_invalid(self) -> None:
        response = {"device_id": "phone", "device_secret": 271828}

        with pytest.raises(ValueError, match="PairResult") as caught:
            wire_models.from_domain(wire_models.PairResult, response)

        assert "preview_key" in str(caught.value)
        assert "271828" not in str(caught.value)
        assert caught.value.__suppress_context__
