from __future__ import annotations

import dataclasses
import importlib.resources
from typing import Annotated

import pydantic
import pydantic.dataclasses

from apollo_dev.fakes import schemas as fakes_schemas
from apollo_dev.voice_cases import domain

_STRICT = pydantic.ConfigDict(extra="forbid")


@pydantic.dataclasses.dataclass(frozen=True, config=_STRICT)
class _SayDto(domain.Say):
    pass


@pydantic.dataclasses.dataclass(frozen=True, config=_STRICT)
class _DeliverDto(domain.Deliver):
    pass


@pydantic.dataclasses.dataclass(frozen=True, config=_STRICT)
class _NoteDto(domain.Note):
    pass


@pydantic.dataclasses.dataclass(frozen=True, config=_STRICT)
class _WaitDto(domain.Wait):
    pass


@pydantic.dataclasses.dataclass(frozen=True, config=_STRICT)
class _WaitForDto(domain.WaitFor):
    pass


@pydantic.dataclasses.dataclass(frozen=True, config=_STRICT)
class _ScreenDto(domain.Screen):
    pass


_StepDto = Annotated[
    _SayDto | _DeliverDto | _NoteDto | _WaitDto | _WaitForDto | _ScreenDto,
    pydantic.Discriminator("do"),
]


@pydantic.dataclasses.dataclass(frozen=True, config=_STRICT)
class _CaseDto(domain.Case):
    steps: tuple[_StepDto, ...]


class _CasesDto(pydantic.BaseModel):
    model_config = _STRICT

    cases: tuple[_CaseDto, ...]


_CASES = pydantic.TypeAdapter(tuple[domain.Case, ...])
_RECORDING = pydantic.TypeAdapter(domain.Recording)


def built_in_cases() -> tuple[domain.Case, ...]:
    source = importlib.resources.files(__package__) / "cases.json"
    return parse_cases(source.read_text("utf-8"))


def parse_cases(raw_json: str) -> tuple[domain.Case, ...]:
    checked = fakes_schemas.parse_json(_CasesDto, raw_json, "Invalid voice cases")
    return _CASES.validate_python([dataclasses.asdict(case) for case in checked.cases])


def format_recording(recording: domain.Recording) -> str:
    return _RECORDING.dump_json(recording, indent=1).decode()


def parse_recording(raw_json: str) -> domain.Recording:
    return _RECORDING.validate_json(raw_json)
