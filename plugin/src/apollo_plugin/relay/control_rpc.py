from __future__ import annotations

import dataclasses
import json

import pydantic

from apollo_plugin.push import domain as push_domain
from apollo_plugin.relay import domain
from apollo_plugin.relay import wire_models as wire


class ControlProtocolError(ValueError):
    pass


@dataclasses.dataclass(frozen=True)
class PushReply:
    request_id: int
    result: push_domain.Result


def encode_push(request_id: int, push: push_domain.Request) -> str:
    if isinstance(push, push_domain.Push):
        return wire.Push(
            id=request_id,
            params=wire.PushParams(
                device_id=push.device_id,
                grant=push.grant,
                conversation_id=push.conversation_id,
                kind=push.kind,
                message_id=push.message_id,
                preview=push.preview,
            ),
        ).model_dump_json()
    if isinstance(push, push_domain.BeginPush):
        return wire.BeginPush(
            id=request_id,
            params=wire.BeginPushParams(
                device_id=push.device_id,
                fid=push.fid,
                request_id=push.request_id,
                grant=push.grant,
            ),
        ).model_dump_json()
    return wire.ConfirmPush(
        id=request_id,
        params=wire.ConfirmPushParams(
            device_id=push.device_id,
            fid=push.fid,
            request_id=push.request_id,
            challenge=push.challenge,
        ),
    ).model_dump_json()


def encode_reject(session_id: str, rejection: domain.SessionRejection) -> str:
    return wire.AppReject(
        params=wire.AppRejectParams(session_id=session_id, reason=rejection)
    ).model_dump_json(ensure_ascii=True)


def parse_control_message(raw: str) -> domain.AppConnectSignal | PushReply | None:
    try:
        payload = json.loads(raw)
    except (ValueError, RecursionError) as exc:
        msg = "control message is not valid JSON"
        raise ControlProtocolError(msg) from exc

    if not isinstance(payload, dict):
        msg = "control message must be a JSON object"
        raise ControlProtocolError(msg)
    if payload.get("jsonrpc") != wire.Version.JSONRPC:
        msg = "unsupported jsonrpc version"
        raise ControlProtocolError(msg)

    if "method" not in payload:
        return _parse_push_reply(payload)
    method = payload["method"]
    if not isinstance(method, str):
        msg = "control message method must be a string"
        raise ControlProtocolError(msg)
    if method != wire.Method.APP_CONNECT:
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
    try:
        parsed = wire.PUSH_RESULTS.validate_python(result)
    except pydantic.ValidationError:
        return push_domain.Delivery.FAILED
    if isinstance(parsed, wire.BeginPushResult):
        return parsed.authorized
    if isinstance(parsed, wire.ConfirmPushResult):
        return push_domain.Grant(parsed.grant)
    return parsed.status


def _parse_app_connect_params(raw_params: object) -> domain.AppConnectSignal:
    try:
        params = wire.AppConnectParams.model_validate(raw_params).root
    except pydantic.ValidationError as exc:
        msg = "invalid app_connect params"
        raise ControlProtocolError(msg) from exc
    if isinstance(params, wire.DeviceConnect):
        return domain.DeviceConnectSignal(
            session_id=params.session_id,
            mailbox_id=params.mailbox_id,
            device_id=params.device_id,
        )
    return domain.ChallengeConnectSignal(
        session_id=params.session_id,
        mailbox_id=params.mailbox_id,
        challenge_id=params.challenge_id,
    )
