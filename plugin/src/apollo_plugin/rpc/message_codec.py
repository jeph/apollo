from __future__ import annotations

import json
from typing import TYPE_CHECKING, Any

if TYPE_CHECKING:
    from collections.abc import Mapping

# JSON escapes control characters, so this byte never occurs inside it.
_DATA_SEPARATOR = b"\x00"
_DATA_FIELD = "data"
_BODY_FIELDS = ("params", "result")


class InvalidMessageError(ValueError):
    pass


def encode(message: Mapping[str, object]) -> bytes:
    for name in _BODY_FIELDS:
        body = message.get(name)
        if isinstance(body, dict) and isinstance(body.get(_DATA_FIELD), bytes):
            described = {key: body[key] for key in body if key != _DATA_FIELD}
            text = _encode_json({**message, name: described})
            return b"".join((text, _DATA_SEPARATOR, body[_DATA_FIELD]))
    return _encode_json(message)


def _encode_json(message: Mapping[str, object]) -> bytes:
    return json.dumps(message, separators=(",", ":")).encode()


def decode(raw: bytes) -> dict[str, Any]:
    text, separator, data = raw.partition(_DATA_SEPARATOR)
    message = json.loads(text.decode())
    if not isinstance(message, dict):
        msg = "message is not an object"
        raise InvalidMessageError(msg)
    if not separator:
        return message
    for name in _BODY_FIELDS:
        body = message.get(name)
        if isinstance(body, dict):
            body[_DATA_FIELD] = data
            return message
    msg = "data without a message to belong to"
    raise InvalidMessageError(msg)
