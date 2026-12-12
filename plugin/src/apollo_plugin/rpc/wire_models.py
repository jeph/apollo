from __future__ import annotations

import pydantic

from apollo_plugin.rpc import domain as rpc_domain

REASON_UNSUPPORTED_PROTOCOL_VERSION = "unsupported_protocol_version"
REASON_PAIRING_UNAVAILABLE = "pairing_unavailable"
REASON_INVALID_PARAMS = "invalid_params"


class ApolloWireModel(pydantic.BaseModel):
    model_config = pydantic.ConfigDict(
        strict=True,
        json_schema_serialization_defaults_required=True,
    )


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
