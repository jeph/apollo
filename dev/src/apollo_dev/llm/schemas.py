from __future__ import annotations

import json
from typing import Any, Literal

import pydantic

from apollo_dev.llm import domain

_HTTP_OK = 200


class ToolCallInputDto(pydantic.BaseModel):
    model_config = pydantic.ConfigDict(extra="forbid")

    id: pydantic.StrictStr = pydantic.Field(min_length=1)
    name: pydantic.StrictStr = pydantic.Field(min_length=1)
    arguments: pydantic.StrictStr | dict[str, Any] = pydantic.Field(
        default_factory=dict,
    )

    @pydantic.field_validator("arguments")
    @classmethod
    def validate_arguments_json(
        cls,
        value: str | dict[str, Any],
    ) -> str | dict[str, Any]:
        if isinstance(value, str):
            try:
                json.loads(value)
            except json.JSONDecodeError as error:
                msg = f"Tool call 'arguments' string must be valid JSON: {error.msg}"
                raise ValueError(msg) from error
        return value

    def to_domain(self) -> domain.ToolCall:
        encoded_args = (
            self.arguments
            if isinstance(self.arguments, str)
            else json.dumps(self.arguments, sort_keys=True)
        )
        return domain.ToolCall(
            id=self.id,
            name=self.name,
            arguments=encoded_args,
        )


class ScriptedReplyInputDto(pydantic.BaseModel):
    model_config = pydantic.ConfigDict(extra="forbid")

    content: pydantic.StrictStr = ""
    reasoning_content: pydantic.StrictStr = ""
    tool_calls: tuple[ToolCallInputDto, ...] = ()
    finish_reason: pydantic.StrictStr | None = None
    status_code: pydantic.StrictInt = pydantic.Field(default=_HTTP_OK, ge=100, le=599)
    error_message: pydantic.StrictStr = ""
    chunk_size: pydantic.StrictInt = pydantic.Field(default=0, ge=0)
    chunk_delay_ms: pydantic.StrictInt = pydantic.Field(default=0, ge=0)

    @pydantic.model_validator(mode="after")
    def validate_reply_consistency(self) -> ScriptedReplyInputDto:
        has_output = bool(self.content or self.reasoning_content or self.tool_calls)
        if self.status_code == _HTTP_OK:
            if self.error_message:
                msg = "'error_message' requires a non-200 'status_code'."
                raise ValueError(msg)
            if not has_output:
                msg = (
                    "A 200 reply must specify at least one of 'content', "
                    "'reasoning_content', or 'tool_calls'."
                )
                raise ValueError(msg)
            return self

        if has_output:
            msg = (
                "Error replies (non-200 'status_code') cannot set 'content', "
                "'reasoning_content', or 'tool_calls'."
            )
            raise ValueError(msg)
        return self

    def to_domain(self) -> domain.ScriptedReply:
        tool_calls = tuple(item.to_domain() for item in self.tool_calls)
        default_finish = "tool_calls" if tool_calls else "stop"
        finish_reason = (
            self.finish_reason if self.finish_reason is not None else default_finish
        )
        return domain.ScriptedReply(
            content=self.content,
            reasoning_content=self.reasoning_content,
            tool_calls=tool_calls,
            finish_reason=finish_reason,
            status_code=self.status_code,
            error_message=self.error_message,
            chunk_size=self.chunk_size,
            chunk_delay_ms=self.chunk_delay_ms,
        )


class QueueRepliesRequestDto(pydantic.BaseModel):
    model_config = pydantic.ConfigDict(extra="forbid")

    replies: tuple[ScriptedReplyInputDto, ...] = pydantic.Field(min_length=1)


class LlmHealthResponseDto(pydantic.BaseModel):
    model_config = pydantic.ConfigDict(extra="forbid")

    status: Literal["ok"]
    model: pydantic.StrictStr = pydantic.Field(min_length=1)


class ModelEntryDto(pydantic.BaseModel):
    model_config = pydantic.ConfigDict(extra="forbid")

    id: pydantic.StrictStr = pydantic.Field(min_length=1)
    object: Literal["model"]
    owned_by: pydantic.StrictStr


class ModelsResponseDto(pydantic.BaseModel):
    model_config = pydantic.ConfigDict(extra="forbid")

    object: Literal["list"]
    data: tuple[ModelEntryDto, ...]


class QueueResponseDto(pydantic.BaseModel):
    model_config = pydantic.ConfigDict(extra="forbid")

    queued: pydantic.StrictInt = pydantic.Field(ge=1)


class ResetResponseDto(pydantic.BaseModel):
    model_config = pydantic.ConfigDict(extra="forbid")

    status: Literal["reset"]


class RecordedMessageDto(pydantic.BaseModel):
    model_config = pydantic.ConfigDict(extra="forbid")

    role: pydantic.StrictStr
    content: pydantic.StrictStr


class RecordedRequestDto(pydantic.BaseModel):
    model_config = pydantic.ConfigDict(extra="forbid")

    model: pydantic.StrictStr
    stream: pydantic.StrictBool
    messages: tuple[RecordedMessageDto, ...]


class RecordedRequestsResponseDto(pydantic.BaseModel):
    model_config = pydantic.ConfigDict(extra="forbid")

    requests: tuple[RecordedRequestDto, ...]


def _format_validation_error(context: str, error: pydantic.ValidationError) -> str:
    details: list[str] = []
    for item in error.errors(include_url=False):
        location = ".".join(str(part) for part in item["loc"])
        prefix = f"{location}: " if location else ""
        details.append(f"  - {prefix}{item['msg']}")
    return f"{context}:\n" + "\n".join(details)


def parse_tool_call_json(raw_json: str) -> domain.ToolCall:
    try:
        dto = ToolCallInputDto.model_validate_json(raw_json)
    except pydantic.ValidationError as error:
        msg = _format_validation_error("Invalid tool call JSON", error)
        raise domain.SchemaError(msg) from error
    return dto.to_domain()


def parse_reply_fields(raw_fields: dict[str, object]) -> domain.ScriptedReply:
    try:
        dto = ScriptedReplyInputDto.model_validate(raw_fields)
    except pydantic.ValidationError as error:
        msg = _format_validation_error("Invalid scripted reply", error)
        raise domain.SchemaError(msg) from error
    return dto.to_domain()


def parse_queue_payload_json(raw_json: str) -> tuple[domain.ScriptedReply, ...]:
    try:
        dto = QueueRepliesRequestDto.model_validate_json(raw_json)
    except pydantic.ValidationError as error:
        msg = _format_validation_error("Invalid queue payload", error)
        raise domain.SchemaError(msg) from error
    return tuple(item.to_domain() for item in dto.replies)


def serialize_queue_payload(
    replies: tuple[domain.ScriptedReply, ...],
) -> dict[str, object]:
    wire_replies: list[dict[str, object]] = []
    for reply in replies:
        entry: dict[str, object] = {
            "content": reply.content,
            "reasoning_content": reply.reasoning_content,
            "finish_reason": reply.finish_reason,
            "status_code": reply.status_code,
            "error_message": reply.error_message,
            "chunk_size": reply.chunk_size,
            "chunk_delay_ms": reply.chunk_delay_ms,
        }
        if reply.tool_calls:
            entry["tool_calls"] = [
                {
                    "id": call.id,
                    "name": call.name,
                    "arguments": call.arguments,
                }
                for call in reply.tool_calls
            ]
        wire_replies.append(entry)
    return {"replies": wire_replies}


def parse_health_response(raw_json: str) -> domain.LlmHealth:
    try:
        dto = LlmHealthResponseDto.model_validate_json(raw_json)
    except pydantic.ValidationError as error:
        msg = _format_validation_error("Invalid fake-llm /health response", error)
        raise domain.SchemaError(msg) from error
    return domain.LlmHealth(status=dto.status, model=dto.model)


def parse_models_response(raw_json: str) -> tuple[domain.ModelInfo, ...]:
    try:
        dto = ModelsResponseDto.model_validate_json(raw_json)
    except pydantic.ValidationError as error:
        msg = _format_validation_error("Invalid fake-llm /v1/models response", error)
        raise domain.SchemaError(msg) from error
    return tuple(
        domain.ModelInfo(id=item.id, object=item.object, owned_by=item.owned_by)
        for item in dto.data
    )


def parse_queue_response(raw_json: str) -> domain.QueueResult:
    try:
        dto = QueueResponseDto.model_validate_json(raw_json)
    except pydantic.ValidationError as error:
        msg = _format_validation_error(
            "Invalid fake-llm /_control/queue response",
            error,
        )
        raise domain.SchemaError(msg) from error
    return domain.QueueResult(queued=dto.queued)


def parse_reset_response(raw_json: str) -> domain.ResetResult:
    try:
        dto = ResetResponseDto.model_validate_json(raw_json)
    except pydantic.ValidationError as error:
        msg = _format_validation_error(
            "Invalid fake-llm /_control/reset response",
            error,
        )
        raise domain.SchemaError(msg) from error
    return domain.ResetResult(status=dto.status)


def parse_requests_response(raw_json: str) -> tuple[domain.RecordedRequest, ...]:
    try:
        dto = RecordedRequestsResponseDto.model_validate_json(raw_json)
    except pydantic.ValidationError as error:
        msg = _format_validation_error(
            "Invalid fake-llm /_control/requests response",
            error,
        )
        raise domain.SchemaError(msg) from error
    return tuple(
        domain.RecordedRequest(
            model=request.model,
            stream=request.stream,
            messages=tuple(
                domain.RecordedMessage(role=message.role, content=message.content)
                for message in request.messages
            ),
        )
        for request in dto.requests
    )
