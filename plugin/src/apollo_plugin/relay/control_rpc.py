from __future__ import annotations

import dataclasses
import json

from apollo_plugin.push import domain as push_domain
from apollo_plugin.relay import domain

JSONRPC_VERSION = "2.0"
METHOD_APP_CONNECT = "app_connect"
METHOD_APP_REJECT = "app_reject"
METHOD_PUSH = "push"
METHOD_BEGIN_PUSH = "begin_push"
METHOD_CONFIRM_PUSH = "confirm_push"


class ControlProtocolError(ValueError):
    pass


@dataclasses.dataclass(frozen=True)
class PushReply:
    request_id: int
    result: push_domain.Result


def encode_push(request_id: int, push: push_domain.Request) -> str:
    params: dict[str, str | None] = {"device_id": push.device_id}
    if isinstance(push, push_domain.Push):
        method = METHOD_PUSH
        params.update(
            grant=push.grant, conversation_id=push.conversation_id, kind=push.kind.value
        )
        if push.preview is not None:
            params["preview"] = push.preview
    else:
        params.update(fid=push.fid, request_id=push.request_id)
        if isinstance(push, push_domain.BeginPush):
            method = METHOD_BEGIN_PUSH
            params["grant"] = push.grant
        else:
            method = METHOD_CONFIRM_PUSH
            params["challenge"] = push.challenge
    return json.dumps(
        {
            "jsonrpc": JSONRPC_VERSION,
            "id": request_id,
            "method": method,
            "params": params,
        },
        ensure_ascii=False,
        separators=(",", ":"),
    )


def encode_reject(session_id: str, rejection: domain.SessionRejection) -> str:
    return json.dumps(
        {
            "jsonrpc": JSONRPC_VERSION,
            "method": METHOD_APP_REJECT,
            "params": {"session_id": session_id, "reason": rejection.value},
        },
        separators=(",", ":"),
    )


def parse_control_message(raw: str) -> domain.AppConnectSignal | PushReply | None:
    try:
        payload = json.loads(raw)
    except (ValueError, RecursionError) as exc:
        msg = "control message is not valid JSON"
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
    return PushReply(request_id, _push_result(payload.get("result")))


def _push_result(result: object) -> push_domain.Result:
    if not isinstance(result, dict) or len(result) != 1:
        return push_domain.Delivery.FAILED
    match result:
        case {"authorized": bool(authorized)}:
            return authorized
        case {"grant": str(grant)} if (
            0 < len(grant) <= push_domain.MAX_GRANT_BYTES
            and grant.isascii()
            and grant.isprintable()
            and " " not in grant
        ):
            return push_domain.Grant(grant)
        case {"status": str(status)}:
            try:
                return push_domain.Delivery(status)
            except ValueError:
                return push_domain.Delivery.FAILED
        case _:
            return push_domain.Delivery.FAILED


def _parse_app_connect_params(raw_params: object) -> domain.AppConnectSignal:
    if not isinstance(raw_params, dict):
        msg = "app_connect params must be an object"
        raise ControlProtocolError(msg)

    session_id = _require_non_empty_str(raw_params.get("session_id"), "session_id")
    mailbox_id = _require_non_empty_str(raw_params.get("mailbox_id"), "mailbox_id")
    device_id = _optional_non_empty_str(raw_params, "device_id")
    challenge_id = _optional_non_empty_str(raw_params, "challenge_id")
    if (device_id is None) == (challenge_id is None):
        msg = "app_connect requires exactly one of device_id or challenge_id"
        raise ControlProtocolError(msg)

    return domain.AppConnectSignal(
        session_id=session_id,
        mailbox_id=mailbox_id,
        device_id=device_id,
        challenge_id=challenge_id,
    )


def _optional_non_empty_str(params: dict[str, object], field_name: str) -> str | None:
    if field_name not in params:
        return None
    return _require_non_empty_str(params[field_name], field_name)


def _require_non_empty_str(value: object, field_name: str) -> str:
    if not isinstance(value, str) or not value.strip():
        msg = f"{field_name} must be a non-empty string"
        raise ControlProtocolError(msg)
    return value
