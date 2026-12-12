from __future__ import annotations

import dataclasses
import json

from apollo_plugin.push import domain as push_domain
from apollo_plugin.relay import domain

JSONRPC_VERSION = "2.0"
METHOD_APP_CONNECT = "app_connect"
METHOD_PUSH = "push"


class ControlProtocolError(ValueError):
    pass


@dataclasses.dataclass(frozen=True)
class PushReply:
    request_id: int
    delivery: push_domain.Delivery


def encode_push(request_id: int, push: push_domain.Push) -> str:
    params = {
        "token": push.token,
        "conversation_id": push.conversation_id,
        "kind": push.kind.value,
    }
    if push.preview is not None:
        params["preview"] = push.preview
    return json.dumps(
        {
            "jsonrpc": JSONRPC_VERSION,
            "id": request_id,
            "method": METHOD_PUSH,
            "params": params,
        },
        ensure_ascii=False,
        separators=(",", ":"),
    )


def parse_control_message(raw: str) -> domain.AppConnectSignal | PushReply | None:
    try:
        payload = json.loads(raw)
    except json.JSONDecodeError as exc:
        msg = f"control message is not valid JSON: {exc}"
        raise ControlProtocolError(msg) from exc

    if not isinstance(payload, dict):
        msg = "control message must be a JSON object"
        raise ControlProtocolError(msg)
    if payload.get("jsonrpc") != JSONRPC_VERSION:
        msg = "unsupported jsonrpc version"
        raise ControlProtocolError(msg)

    if "method" not in payload:
        return _parse_push_reply(payload)
    method = payload["method"]
    if not isinstance(method, str):
        msg = "control message method must be a string"
        raise ControlProtocolError(msg)
    if method != METHOD_APP_CONNECT:
        return None

    return _parse_app_connect_params(payload.get("params"))


def _parse_push_reply(payload: dict[str, object]) -> PushReply | None:
    request_id = payload.get("id")
    if not isinstance(request_id, int) or isinstance(request_id, bool):
        return None
    if "error" in payload:
        return PushReply(request_id, push_domain.Delivery.FAILED)
    result = payload.get("result")
    if not isinstance(result, dict) or "status" not in result:
        return None
    try:
        delivery = push_domain.Delivery(result["status"])
    except ValueError:
        delivery = push_domain.Delivery.FAILED
    return PushReply(request_id, delivery)


def _parse_app_connect_params(raw_params: object) -> domain.AppConnectSignal:
    if not isinstance(raw_params, dict):
        msg = "app_connect params must be an object"
        raise ControlProtocolError(msg)

    session_id = _require_non_empty_str(raw_params.get("session_id"), "session_id")
    mailbox_id = _require_non_empty_str(raw_params.get("mailbox_id"), "mailbox_id")
    raw_device_id = raw_params.get("device_id")
    if raw_device_id is not None and (
        not isinstance(raw_device_id, str) or not raw_device_id.strip()
    ):
        msg = "device_id must be a non-empty string or null"
        raise ControlProtocolError(msg)

    return domain.AppConnectSignal(
        session_id=session_id,
        mailbox_id=mailbox_id,
        device_id=raw_device_id,
    )


def _require_non_empty_str(value: object, field_name: str) -> str:
    if not isinstance(value, str) or not value.strip():
        msg = f"{field_name} must be a non-empty string"
        raise ControlProtocolError(msg)
    return value
