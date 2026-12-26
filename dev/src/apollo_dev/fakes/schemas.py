from __future__ import annotations

import pydantic

from apollo_dev.fakes import domain


class StrictDto(pydantic.BaseModel):
    model_config = pydantic.ConfigDict(extra="forbid")


def format_validation_error(context: str, error: pydantic.ValidationError) -> str:
    details: list[str] = []
    for item in error.errors(include_url=False):
        location = ".".join(str(part) for part in item["loc"])
        prefix = f"{location}: " if location else ""
        details.append(f"  - {prefix}{item['msg']}")
    return f"{context}:\n" + "\n".join(details)


def parse_json[Dto: pydantic.BaseModel](
    dto_type: type[Dto],
    raw_json: str,
    context: str,
) -> Dto:
    try:
        return dto_type.model_validate_json(raw_json)
    except pydantic.ValidationError as error:
        msg = format_validation_error(context, error)
        raise domain.SchemaError(msg) from error
