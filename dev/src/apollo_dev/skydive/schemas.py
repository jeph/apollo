from __future__ import annotations

from typing import Any

from apollo_dev.fakes import schemas as fakes_schemas
from apollo_dev.skydive import domain
from apollo_dev.voice import schemas as voice_schemas


class _CueDto(fakes_schemas.StrictDto):
    session_id: str


class _SizeDto(fakes_schemas.StrictDto):
    width: int
    height: int


class _PictureDto(_SizeDto):
    at: float
    arrived_ntp_ms: int
    taken_ntp_ms: int | None


class _PicturesDto(fakes_schemas.StrictDto):
    promised: _SizeDto
    count: int
    wrong_size: int
    undated: int
    out_of_order: int
    latest: _PictureDto | None

    def to_domain(self) -> domain.SeenPictures:
        latest = self.latest
        return domain.SeenPictures(
            promised=domain.Size(**self.promised.model_dump()),
            count=self.count,
            wrong_size=self.wrong_size,
            undated=self.undated,
            out_of_order=self.out_of_order,
            latest=None if latest is None else domain.Picture(**latest.model_dump()),
        )


class _CommandDto(fakes_schemas.StrictDto):
    id: str
    command: dict[str, Any]
    status: str | None
    code: str | None = None


class _ToolCallDto(fakes_schemas.StrictDto):
    id: str
    name: str
    arguments: dict[str, Any]
    status: str | None
    output: str | None = None


class _SessionDto(voice_schemas.RecordDto):
    platform: str
    pictures: _PicturesDto
    commands: tuple[_CommandDto, ...]
    tools: tuple[_ToolCallDto, ...]

    def to_domain(self) -> domain.Session:
        return domain.Session(
            id=self.id,
            state=self.state,
            ended_by=self.ended_by,
            platform=self.platform,
            audio=self.audio.to_domain(),
            pictures=self.pictures.to_domain(),
            commands=tuple(
                domain.Command(**command.model_dump()) for command in self.commands
            ),
            tools=tuple(domain.ToolCall(**tool.model_dump()) for tool in self.tools),
            headers=self.headers,
            session=self.session,
            received=tuple(entry.to_domain() for entry in self.received),
            sent=tuple(entry.to_domain() for entry in self.sent),
        )


class _SessionsDto(fakes_schemas.StrictDto):
    sessions: tuple[_SessionDto, ...]


def parse_cue_response(raw_json: str) -> domain.CueResult:
    context = "Invalid fake-voice /_control/skydive/cue response"
    dto = fakes_schemas.parse_json(_CueDto, raw_json, context)
    return domain.CueResult(session_id=dto.session_id)


def parse_sessions_response(raw_json: str) -> tuple[domain.Session, ...]:
    context = "Invalid fake-voice /_control/skydive/sessions response"
    dto = fakes_schemas.parse_json(_SessionsDto, raw_json, context)
    return tuple(session.to_domain() for session in dto.sessions)
