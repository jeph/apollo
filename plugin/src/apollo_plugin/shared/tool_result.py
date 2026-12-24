from __future__ import annotations

import json
from typing import TYPE_CHECKING

if TYPE_CHECKING:
    from collections.abc import Collection, Mapping


def encode(payload: Mapping[str, object]) -> str:
    return json.dumps(payload, ensure_ascii=False)


def failure(message: str, reason: str | None = None) -> str:
    payload = {"error": message}
    if reason is not None:
        payload["reason"] = reason
    return encode(payload)


def for_step(result: str, *, keep: Collection[str]) -> str:
    try:
        payload = json.loads(result)
    except ValueError:
        return failure(result)
    if not isinstance(payload, dict):
        return failure(result)
    if "error" in payload:
        return failure(str(payload["error"]), payload.get("reason"))
    return encode({key: value for key, value in payload.items() if key in keep})
