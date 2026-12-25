from __future__ import annotations

from typing import TYPE_CHECKING, Any, Literal

import pydantic

from apollo_dev.fakes import schemas as fakes_schemas
from apollo_dev.voice import domain

if TYPE_CHECKING:
    from collections.abc import Mapping


class _StrictDto(pydantic.BaseModel):
    model_config = pydantic.ConfigDict(extra="forbid")


class _ScriptBatchDto(_StrictDto):
    scripts: tuple[dict[str, Any], ...] = pydantic.Field(min_length=1)


class _HealthDto(_StrictDto):
    status: Literal["ok"]


class _QueueDto(_StrictDto):
    queued: pydantic.StrictInt = pydantic.Field(ge=1)


class _ResetDto(_StrictDto):
    status: Literal["reset"]


class _CueDto(_StrictDto):
    call_id: pydantic.StrictStr


class _UsageWindowDto(pydantic.BaseModel):
    used_percent: pydantic.StrictInt
    reset_at: pydantic.StrictInt


class _RateLimitDto(pydantic.BaseModel):
    primary_window: _UsageWindowDto


class _UsageDto(pydantic.BaseModel):
    rate_limit: _RateLimitDto


class _LookDto(_StrictDto):
    kind: domain.LookKind = pydantic.Field(alias="for")
    model: pydantic.StrictStr
    asked: pydantic.StrictStr
    picture_bytes: pydantic.StrictInt | None
    headers: dict[str, Any]


class _LooksDto(_StrictDto):
    looks: tuple[_LookDto, ...]


class _AudioDto(_StrictDto):
    seconds: float
    speech_seconds: float
    loudest_level: float


class _LoggedMessageDto(_StrictDto):
    at: float
    message: dict[str, Any]


class _CallDto(_StrictDto):
    id: pydantic.StrictStr
    state: pydantic.StrictStr
    ended_by: pydantic.StrictStr | None
    headers: dict[str, Any]
    session: dict[str, Any]
    audio: _AudioDto
    received: tuple[_LoggedMessageDto, ...]
    sent: tuple[_LoggedMessageDto, ...]


class _CallsDto(_StrictDto):
    calls: tuple[_CallDto, ...]


def parse_scripts_json(raw_json: str) -> tuple[Mapping[str, object], ...]:
    context = "Invalid voice scripts"
    return fakes_schemas.parse_json(_ScriptBatchDto, raw_json, context).scripts


def parse_health_response(raw_json: str) -> domain.VoiceHealth:
    context = "Invalid fake-voice /health response"
    dto = fakes_schemas.parse_json(_HealthDto, raw_json, context)
    return domain.VoiceHealth(status=dto.status)


def parse_queue_response(raw_json: str) -> domain.QueueResult:
    context = "Invalid fake-voice queue response"
    dto = fakes_schemas.parse_json(_QueueDto, raw_json, context)
    return domain.QueueResult(queued=dto.queued)


def parse_usage_response(raw_json: str) -> domain.Allowance:
    context = "Invalid fake-voice /_control/usage response"
    dto = fakes_schemas.parse_json(_UsageDto, raw_json, context)
    window = dto.rate_limit.primary_window
    return domain.Allowance(window.used_percent, window.reset_at)


def parse_reset_response(raw_json: str) -> domain.ResetResult:
    context = "Invalid fake-voice /_control/reset response"
    dto = fakes_schemas.parse_json(_ResetDto, raw_json, context)
    return domain.ResetResult(status=dto.status)


def parse_cue_response(raw_json: str) -> domain.CueResult:
    context = "Invalid fake-voice /_control/cue response"
    dto = fakes_schemas.parse_json(_CueDto, raw_json, context)
    return domain.CueResult(call_id=dto.call_id)


def parse_looks_response(raw_json: str) -> tuple[domain.AskedLook, ...]:
    context = "Invalid fake-voice /_control/looks response"
    dto = fakes_schemas.parse_json(_LooksDto, raw_json, context)
    return tuple(domain.AskedLook(**look.model_dump()) for look in dto.looks)


def parse_calls_response(raw_json: str) -> tuple[domain.VoiceCall, ...]:
    context = "Invalid fake-voice /_control/calls response"
    dto = fakes_schemas.parse_json(_CallsDto, raw_json, context)
    return tuple(_to_call(call) for call in dto.calls)


def _to_call(dto: _CallDto) -> domain.VoiceCall:
    return domain.VoiceCall(
        id=dto.id,
        state=dto.state,
        ended_by=dto.ended_by,
        headers=dto.headers,
        session=dto.session,
        audio=domain.ReceivedAudio(
            seconds=dto.audio.seconds,
            speech_seconds=dto.audio.speech_seconds,
            loudest_level=dto.audio.loudest_level,
        ),
        received=_to_log(dto.received),
        sent=_to_log(dto.sent),
    )


def _to_log(entries: tuple[_LoggedMessageDto, ...]) -> tuple[domain.LoggedMessage, ...]:
    return tuple(domain.LoggedMessage(entry.at, entry.message) for entry in entries)
