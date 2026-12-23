from __future__ import annotations

import json

TOOL_NAME = "look_at_screen"


def success(app: str | None, attachment_id: str) -> str:
    return json.dumps({"app": app, "attachment_id": attachment_id}, ensure_ascii=False)


def failure(message: str) -> str:
    return json.dumps({"error": message}, ensure_ascii=False)


def for_step(result: str) -> str:
    try:
        payload = json.loads(result)
    except ValueError:
        return failure(result)
    if not isinstance(payload, dict):
        return failure(result)
    if "attachment_id" in payload:
        return success(payload.get("app"), payload["attachment_id"])
    return failure(str(payload.get("error", result)))
