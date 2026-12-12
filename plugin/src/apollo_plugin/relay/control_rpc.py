from __future__ import annotations

import json

from apollo_plugin.relay import domain

JSONRPC_VERSION = "2.0"
METHOD_APP_CONNECT = "app_connect"


class ControlProtocolError(ValueError):
    pass


def parse_control_message(raw: str) -> domain.AppConnectSignal | None:
    try:
        payload = json.loads(raw)
    except json.JSONDecodeError as exc:
        msg = f"control message is not valid JSON: {exc}"
        raise ControlProtocolError(msg) from exc

    if not isinstance(payload, dict):
        msg = "control message must be a JSON object"
        raise ControlProtocolError(msg)
    if payload.get("jsonrpc") != JSONRPC_VERSION:
        msg = f"unsupported jsonrpc version: {payload.get('jsonrpc')!r}"
        raise ControlProtocolError(msg)

    method = payload.get("method")
    if method is None:
        return None
    if not isinstance(method, str):
        msg = "control message method must be a string"
        raise ControlProtocolError(msg)
    if method != METHOD_APP_CONNECT:
        return None

    return _parse_app_connect_params(payload.get("params"))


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
