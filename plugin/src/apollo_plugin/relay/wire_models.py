import enum
from typing import Annotated, Literal, TypeAlias

import pydantic

from apollo_plugin.push import domain as push_domain
from apollo_plugin.relay import domain
from apollo_plugin.shared import schema


class Version(enum.StrEnum):
    JSONRPC = "2.0"


class Method(enum.StrEnum):
    APP_CONNECT = "app_connect"
    APP_REJECT = "app_reject"
    PING = "ping"
    BEGIN_PUSH = "begin_push"
    CONFIRM_PUSH = "confirm_push"
    PUSH = "push"


class ErrorCode(enum.IntEnum):
    PARSE_ERROR = -32700
    INVALID_REQUEST = -32600
    METHOD_NOT_FOUND = -32601
    INVALID_PARAMS = -32602
    PUSH_DISABLED = -32001
    PUSH_BUSY = -32002
    INVALID_PROOF = -32003
    CHALLENGE_UNAVAILABLE = -32004


_NonBlank: TypeAlias = Annotated[str, pydantic.Field(pattern=r"\S")]
_Secret: TypeAlias = Annotated[str, pydantic.Field(repr=False)]


class _Connect(pydantic.BaseModel):
    model_config = pydantic.ConfigDict(
        strict=True, extra="ignore", regex_engine="python-re"
    )

    session_id: _NonBlank
    mailbox_id: _NonBlank


class DeviceConnect(_Connect):
    device_id: _NonBlank


class ChallengeConnect(_Connect):
    challenge_id: _NonBlank


class AppConnectParams(pydantic.RootModel[DeviceConnect | ChallengeConnect]):
    model_config = pydantic.ConfigDict(
        json_schema_extra={"not": {"required": ["device_id", "challenge_id"]}}
    )

    @pydantic.model_validator(mode="before")
    @classmethod
    def require_single_identity(cls, value: object) -> object:
        if isinstance(value, dict) and "device_id" in value and "challenge_id" in value:
            msg = "app_connect requires a single identity"
            raise ValueError(msg)
        return value


class _Payload(pydantic.BaseModel):
    model_config = pydantic.ConfigDict(strict=True, extra="forbid")


class AppRejectParams(_Payload):
    session_id: str
    reason: domain.SessionRejection


class _Enrollment(_Payload):
    device_id: _Secret
    fid: _Secret
    request_id: _Secret


class BeginPushParams(_Enrollment):
    grant: str | None = pydantic.Field(default=None, repr=False)


class ConfirmPushParams(_Enrollment):
    challenge: _Secret


class PushParams(_Payload):
    device_id: _Secret
    grant: _Secret
    conversation_id: str
    kind: push_domain.Kind
    message_id: Annotated[int, schema.POSITIVE_ROW_ID] | None = pydantic.Field(
        default=None, exclude_if=lambda value: value is None
    )
    preview: str | None = pydantic.Field(
        default=None, repr=False, exclude_if=lambda preview: preview is None
    )


class PingResult(_Payload):
    ok: bool


class BeginPushResult(_Payload):
    authorized: bool


class ConfirmPushResult(_Payload):
    grant: str = pydantic.Field(
        pattern=r"^[!-~]+$", max_length=push_domain.MAX_GRANT_BYTES, repr=False
    )


class PushResult(_Payload):
    status: push_domain.Delivery = pydantic.Field(strict=False)


PushResults: TypeAlias = BeginPushResult | ConfirmPushResult | PushResult
PUSH_RESULTS = pydantic.TypeAdapter[PushResults](PushResults)

_RPCId: TypeAlias = str | int | float | None


class _Message(pydantic.BaseModel):
    model_config = pydantic.ConfigDict(
        strict=True, json_schema_serialization_defaults_required=True
    )

    jsonrpc: Literal[Version.JSONRPC] = Version.JSONRPC


class AppConnect(_Message):
    method: Literal[Method.APP_CONNECT] = Method.APP_CONNECT
    params: AppConnectParams


class AppReject(_Message):
    model_config = pydantic.ConfigDict(json_schema_extra={"not": {"required": ["id"]}})

    method: Literal[Method.APP_REJECT] = Method.APP_REJECT
    params: AppRejectParams


class _Request(_Message):
    id: _RPCId


class Ping(_Request):
    method: Literal[Method.PING] = Method.PING


class BeginPush(_Request):
    method: Literal[Method.BEGIN_PUSH] = Method.BEGIN_PUSH
    params: BeginPushParams


class ConfirmPush(_Request):
    method: Literal[Method.CONFIRM_PUSH] = Method.CONFIRM_PUSH
    params: ConfirmPushParams


class Push(_Request):
    method: Literal[Method.PUSH] = Method.PUSH
    params: PushParams


class Success(_Request):
    model_config = pydantic.ConfigDict(
        json_schema_extra={"not": {"required": ["error"]}}
    )

    result: PingResult | PushResults


class Error(_Payload):
    code: ErrorCode
    message: str


class Failure(_Request):
    model_config = pydantic.ConfigDict(
        json_schema_extra={"not": {"required": ["result"]}}
    )

    error: Error


class RelaySchema(
    pydantic.RootModel[
        AppConnect
        | AppReject
        | Ping
        | BeginPush
        | ConfirmPush
        | Push
        | Success
        | Failure
    ]
):
    pass
