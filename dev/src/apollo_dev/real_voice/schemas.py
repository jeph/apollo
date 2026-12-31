from __future__ import annotations

import pydantic

from apollo_dev.real_voice import domain

_NOT_SIGNED_IN = "not signed in"


class _WindowDto(pydantic.BaseModel):
    used_percent: pydantic.StrictInt
    reset_at: pydantic.StrictInt


class _RateLimitDto(pydantic.BaseModel):
    primary_window: _WindowDto
    secondary_window: _WindowDto | None = None


class _AllowanceDto(pydantic.BaseModel):
    rate_limit: _RateLimitDto


class _AnswerDto(pydantic.BaseModel):
    failure: str | None = None


class _ReplyDto(pydantic.BaseModel):
    status: int
    content_type: str
    location: str | None
    session_id: str | None = None
    body: str


class _HangUpDto(pydantic.BaseModel):
    outcome: domain.HangUp | None = None
    refusal: str | None = None


def _parse[Dto: pydantic.BaseModel](dto_type: type[Dto], raw_answer: str) -> Dto:
    try:
        return dto_type.model_validate_json(raw_answer)
    except pydantic.ValidationError:
        msg = "The login host sent an unexpected answer."
        raise domain.LoginHostError(msg) from None


def check_failure(raw_answer: str) -> None:
    failure = _parse(_AnswerDto, raw_answer).failure
    if failure == _NOT_SIGNED_IN:
        msg = "The ChatGPT login is missing or expired. Sign in again on its host."
        raise domain.NotSignedInError(msg)
    if failure is not None:
        msg = f"The request from the login host failed ({failure})."
        raise domain.LoginHostError(msg)


def parse_reply(raw_answer: str) -> domain.Reply:
    dto = _parse(_ReplyDto, raw_answer)
    return domain.Reply(
        status=dto.status,
        content_type=dto.content_type,
        location=dto.location,
        session_id=dto.session_id,
        body=dto.body.encode(),
    )


def parse_hang_up(raw_answer: str) -> domain.HangUp:
    dto = _parse(_HangUpDto, raw_answer)
    if dto.outcome is None:
        raise domain.HangUpRefusedError(dto.refusal)
    return dto.outcome


def read_used_share(reply: domain.Reply) -> domain.UsedShare:
    try:
        limit = _AllowanceDto.model_validate_json(reply.body).rate_limit
    except pydantic.ValidationError:
        msg = f"ChatGPT did not tell the allowance (HTTP {reply.status})."
        raise domain.LoginHostError(msg) from None
    windows = [limit.primary_window]
    if limit.secondary_window is not None:
        windows.append(limit.secondary_window)
    fullest = max(windows, key=lambda window: window.used_percent)
    return domain.UsedShare(fullest.used_percent, fullest.reset_at)
