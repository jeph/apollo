from __future__ import annotations

import enum

import pydantic

from apollo_plugin.rpc import domain as rpc_domain

REASON_UNSUPPORTED_PROTOCOL_VERSION = "unsupported_protocol_version"
REASON_PAIRING_UNAVAILABLE = "pairing_unavailable"
REASON_UNAUTHORIZED = "unauthorized"
REASON_GATEWAY_UNAVAILABLE = "gateway_unavailable"
REASON_INVALID_PARAMS = "invalid_params"


class ApolloWireModel(pydantic.BaseModel):
    model_config = pydantic.ConfigDict(
        strict=True,
        json_schema_serialization_defaults_required=True,
    )


class WireTurnStatus(enum.StrEnum):
    STARTED = "started"
    FINISHED = "finished"
    STOPPED = "stopped"
    FAILED = "failed"


class WireMessageRole(enum.StrEnum):
    USER = "user"
    ASSISTANT = "assistant"


class HelloParams(ApolloWireModel):
    protocol_version: int


class HelloResult(ApolloWireModel):
    protocol_version: int
    plugin_version: str
    min_protocol_version: int
    max_protocol_version: int


class PairParams(ApolloWireModel):
    device_name: str


class PairResult(ApolloWireModel):
    device_id: str
    device_secret: str
    preview_key: str


class SendParams(ApolloWireModel):
    conversation_id: str
    client_message_id: str
    text: str


class SendResult(ApolloWireModel):
    conversation_id: str
    client_message_id: str
    deduplicated: bool


class StopParams(ApolloWireModel):
    conversation_id: str


class StopResult(ApolloWireModel):
    conversation_id: str
    stopped: bool


class TurnEventParams(ApolloWireModel):
    conversation_id: str
    status: WireTurnStatus
    timestamp_ms: int
    client_message_id: str | None = None
    error: str | None = None


class MessageEventParams(ApolloWireModel):
    conversation_id: str
    role: WireMessageRole
    content: str
    timestamp_ms: int
    message_id: int | None = None
    client_message_id: str | None = None


class DeltaEventParams(ApolloWireModel):
    conversation_id: str
    delta: str
    timestamp_ms: int
    reset: bool = False


class RpcErrorData(ApolloWireModel):
    reason: str
    details: str
    min_protocol_version: int | None = None
    max_protocol_version: int | None = None


class ApolloWireSchema(ApolloWireModel):
    hello_params: HelloParams
    hello_result: HelloResult
    pair_params: PairParams
    pair_result: PairResult
    send_params: SendParams
    send_result: SendResult
    stop_params: StopParams
    stop_result: StopResult
    turn_event_params: TurnEventParams
    message_event_params: MessageEventParams
    delta_event_params: DeltaEventParams
    rpc_error_data: RpcErrorData


def hello_params_to_domain(params: HelloParams) -> rpc_domain.HelloRequest:
    return rpc_domain.HelloRequest(protocol_version=params.protocol_version)


def hello_result_from_domain(response: rpc_domain.HelloResponse) -> HelloResult:
    return HelloResult(
        protocol_version=response.protocol_version,
        plugin_version=response.plugin_version,
        min_protocol_version=response.min_protocol_version,
        max_protocol_version=response.max_protocol_version,
    )


def pair_params_to_domain(params: PairParams) -> rpc_domain.PairRequest:
    return rpc_domain.PairRequest(device_name=params.device_name)


def pair_result_from_domain(response: rpc_domain.PairResponse) -> PairResult:
    return PairResult(
        device_id=response.device_id,
        device_secret=response.device_secret,
        preview_key=response.preview_key,
    )


def send_params_to_domain(params: SendParams) -> rpc_domain.SendRequest:
    return rpc_domain.SendRequest(
        conversation_id=params.conversation_id,
        client_message_id=params.client_message_id,
        text=params.text,
    )


def send_result_from_domain(response: rpc_domain.SendResponse) -> SendResult:
    return SendResult(
        conversation_id=response.conversation_id,
        client_message_id=response.client_message_id,
        deduplicated=response.deduplicated,
    )


def stop_params_to_domain(params: StopParams) -> rpc_domain.StopRequest:
    return rpc_domain.StopRequest(conversation_id=params.conversation_id)


def stop_result_from_domain(response: rpc_domain.StopResponse) -> StopResult:
    return StopResult(
        conversation_id=response.conversation_id,
        stopped=response.stopped,
    )
