from __future__ import annotations

import json
from collections.abc import Mapping, Sequence

type JsonObject = Mapping[str, object]


class InvalidPayloadError(ValueError):
    pass


def parse_object(raw: str | bytes) -> JsonObject:
    try:
        parsed: object = json.loads(raw)
    except ValueError as error:
        msg = "The payload must be valid UTF-8 JSON."
        raise InvalidPayloadError(msg) from error
    return as_object(parsed, "payload")


def as_object(value: object, name: str) -> JsonObject:
    if not isinstance(value, Mapping):
        msg = f"'{name}' must be an object."
        raise InvalidPayloadError(msg)
    return {str(key): item for key, item in value.items()}


def as_list(value: object, name: str) -> Sequence[object]:
    if not isinstance(value, list):
        msg = f"'{name}' must be a list."
        raise InvalidPayloadError(msg)
    return value


def as_text(value: object, name: str) -> str:
    if not isinstance(value, str) or not value.strip():
        msg = f"'{name}' must be a string that is not blank."
        raise InvalidPayloadError(msg)
    return value


def read_text(source: JsonObject, name: str) -> str:
    return as_text(source.get(name), name)


def read_optional_text(source: JsonObject, name: str) -> str | None:
    value = source.get(name)
    return None if value is None else as_text(value, name)


def read_texts(source: JsonObject, name: str) -> tuple[str, ...]:
    return tuple(as_text(item, name) for item in as_list(source.get(name, []), name))


def read_flag(source: JsonObject, name: str, *, default: bool) -> bool:
    value = source.get(name, default)
    if not isinstance(value, bool):
        msg = f"'{name}' must be true or false."
        raise InvalidPayloadError(msg)
    return value


def read_whole_number(source: JsonObject, name: str, default: int, *, low: int) -> int:
    value = source.get(name, default)
    if isinstance(value, bool) or not isinstance(value, int) or value < low:
        msg = f"'{name}' must be a whole number of at least {low}."
        raise InvalidPayloadError(msg)
    return value


def read_optional_whole_number(source: JsonObject, name: str) -> int | None:
    if source.get(name) is None:
        return None
    return read_whole_number(source, name, 0, low=0)


def reject_unknown_fields(source: JsonObject, known: set[str]) -> None:
    unknown = sorted(source.keys() - known)
    if unknown:
        msg = f"Unknown field {unknown[0]!r}. Known fields are {sorted(known)}."
        raise InvalidPayloadError(msg)
