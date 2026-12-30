from __future__ import annotations

from apollo_plugin.shared import tool_result

TOOL_NAME = "mobile_look_at_screen"
_STORED = ("app", "attachment_id", "size_bytes")


def success(app: str | None, attachment_id: str, size_bytes: int) -> str:
    return tool_result.encode(
        {"app": app, "attachment_id": attachment_id, "size_bytes": size_bytes}
    )


def for_step(result: str) -> str:
    return tool_result.for_step(result, keep=_STORED)
