use serde::Serialize;
use serde_json::Value;

use crate::mailbox::domain::{
    AppIdentity, DeviceId, PluginControlCommand, SessionId, SessionRejection,
};
use crate::mailbox::wire;
use crate::push::authorization::{Enrollment, PushError, Request, Response};
use crate::push::domain::{self, Delivery, Kind};

pub(super) enum ControlAction {
    Reply(String),
    Push {
        id: Value,
        request: Request,
    },
    Reject {
        session_id: SessionId,
        rejection: SessionRejection,
    },
}

#[derive(Debug, Serialize)]
struct JsonRpcNotification<'a, P> {
    jsonrpc: &'static str,
    method: &'a str,
    params: P,
}

#[derive(Debug, Serialize)]
struct JsonRpcSuccessResponse<R> {
    jsonrpc: &'static str,
    id: Value,
    result: R,
}

#[derive(Debug, Serialize)]
struct JsonRpcErrorBody<'a> {
    code: i64,
    message: &'a str,
}

#[derive(Debug, Serialize)]
struct JsonRpcErrorResponse<'a> {
    jsonrpc: &'static str,
    id: Value,
    error: JsonRpcErrorBody<'a>,
}

pub fn encode_control_command(command: &PluginControlCommand) -> Result<String, serde_json::Error> {
    match command {
        PluginControlCommand::AppConnect {
            session_id,
            mailbox_id,
            identity,
        } => {
            let session_id = session_id.as_str();
            let mailbox_id = mailbox_id.as_str();
            let params = match identity {
                AppIdentity::Device(device) => wire::AppConnectParams::DeviceConnect {
                    session_id,
                    mailbox_id,
                    device_id: device.as_str(),
                },
                AppIdentity::PairingChallenge(challenge) => {
                    wire::AppConnectParams::ChallengeConnect {
                        session_id,
                        mailbox_id,
                        challenge_id: challenge.as_str(),
                    }
                }
            };
            let notification = JsonRpcNotification {
                jsonrpc: wire::JSONRPC_VERSION,
                method: wire::METHOD_APP_CONNECT,
                params,
            };
            serde_json::to_string(&notification)
        }
    }
}

#[must_use]
pub(super) fn handle_incoming_message(raw: &str) -> Option<ControlAction> {
    let Ok(mut value) = serde_json::from_str::<Value>(raw) else {
        return encode_error(Value::Null, wire::ERROR_CODE_PARSE_ERROR, "parse error")
            .map(ControlAction::Reply);
    };
    let Some(object) = value.as_object_mut() else {
        return invalid_request();
    };
    let id = object.remove("id");
    let Some(Value::String(method)) = object.remove("method") else {
        return invalid_request();
    };
    if object.get("jsonrpc").and_then(Value::as_str) != Some(wire::JSONRPC_VERSION)
        || method.is_empty()
    {
        return invalid_request();
    }
    let Some(id) = id else {
        return decode_notification(&method, object.remove("params"));
    };
    if !is_valid_jsonrpc_id(&id) {
        return invalid_request();
    }

    let reply = match method.as_str() {
        wire::METHOD_PING => encode_success(id, wire::PingResult { ok: true }),
        wire::METHOD_PUSH | wire::METHOD_BEGIN_PUSH | wire::METHOD_CONFIRM_PUSH => {
            if let Some(request) = decode_push(&method, object.remove("params")) {
                return Some(ControlAction::Push { id, request });
            }
            encode_error(id, wire::ERROR_CODE_INVALID_PARAMS, "invalid params")
        }
        _ => encode_error(id, wire::ERROR_CODE_METHOD_NOT_FOUND, "method not found"),
    };
    reply.map(ControlAction::Reply)
}

fn invalid_request() -> Option<ControlAction> {
    encode_error(
        Value::Null,
        wire::ERROR_CODE_INVALID_REQUEST,
        "invalid request",
    )
    .map(ControlAction::Reply)
}

fn decode_notification(method: &str, params: Option<Value>) -> Option<ControlAction> {
    if method != wire::METHOD_APP_REJECT {
        return None;
    }
    let params = params.filter(Value::is_object)?;
    let params: wire::AppRejectParams = serde_json::from_value(params).ok()?;
    let rejection = match params.reason {
        wire::SessionRejection::Unauthorized => SessionRejection::Unauthorized,
        wire::SessionRejection::Busy => SessionRejection::Busy,
    };
    Some(ControlAction::Reject {
        session_id: SessionId::new(params.session_id).ok()?,
        rejection,
    })
}

fn decode_push(method: &str, value: Option<Value>) -> Option<Request> {
    let value = value.filter(Value::is_object)?;
    match method {
        wire::METHOD_BEGIN_PUSH => {
            let p: wire::BeginPushParams = serde_json::from_value(value).ok()?;
            let enrollment = Enrollment::new(p.device_id, p.fid, p.request_id)?;
            Some(Request::Begin {
                enrollment,
                grant: p.grant,
            })
        }
        wire::METHOD_CONFIRM_PUSH => {
            let p: wire::ConfirmPushParams = serde_json::from_value(value).ok()?;
            let enrollment = Enrollment::new(p.device_id, p.fid, p.request_id)?;
            Some(Request::Confirm {
                enrollment,
                challenge: p.challenge,
            })
        }
        wire::METHOD_PUSH => {
            let p: wire::PushParams = serde_json::from_value(value).ok()?;
            let kind = match p.kind {
                wire::Kind::Reply => Kind::Reply,
                wire::Kind::Read => Kind::Read,
                wire::Kind::Waiting => Kind::Waiting,
                wire::Kind::Inbox => Kind::Inbox,
                wire::Kind::Failure => Kind::Failure,
                wire::Kind::QuestionTimeout => Kind::QuestionTimeout,
                wire::Kind::ApprovalTimeout => Kind::ApprovalTimeout,
            };
            if !domain::valid_content(&p.conversation_id, kind, p.message_id, p.preview.as_deref())
            {
                return None;
            }
            Some(Request::Notify {
                device: DeviceId::new(p.device_id).ok()?,
                grant: p.grant,
                conversation_id: p.conversation_id,
                kind,
                message_id: p.message_id,
                preview: p.preview,
            })
        }
        _ => None,
    }
}

pub(super) fn encode_push_response(
    id: Value,
    outcome: Result<Response, PushError>,
) -> Option<String> {
    match outcome {
        Ok(Response::Delivery(delivery)) => {
            let status = match delivery {
                Delivery::Sent => wire::Delivery::Sent,
                Delivery::DeadToken => wire::Delivery::DeadToken,
                Delivery::Failed => wire::Delivery::Failed,
            };
            encode_success(id, wire::PushResult { status })
        }
        Ok(Response::Authorized(authorized)) => {
            encode_success(id, wire::BeginPushResult { authorized })
        }
        Ok(Response::Issued(grant)) => {
            encode_success(id, wire::ConfirmPushResult { grant: &grant })
        }
        Err(PushError::Disabled) => {
            encode_error(id, wire::ERROR_CODE_PUSH_DISABLED, "push disabled")
        }
        Err(PushError::Busy) => encode_error(id, wire::ERROR_CODE_PUSH_BUSY, "push busy"),
        Err(PushError::InvalidProof) => {
            encode_error(id, wire::ERROR_CODE_INVALID_PROOF, "invalid push proof")
        }
        Err(PushError::Unavailable) => encode_error(
            id,
            wire::ERROR_CODE_CHALLENGE_UNAVAILABLE,
            "challenge unavailable",
        ),
    }
}

fn is_valid_jsonrpc_id(value: &Value) -> bool {
    value.is_string() || value.is_number() || value.is_null()
}

fn encode_success<R: Serialize>(id: Value, result: R) -> Option<String> {
    let response = JsonRpcSuccessResponse {
        jsonrpc: wire::JSONRPC_VERSION,
        id,
        result,
    };
    serde_json::to_string(&response).ok()
}

fn encode_error(id: Value, code: i64, message: &str) -> Option<String> {
    let response = JsonRpcErrorResponse {
        jsonrpc: wire::JSONRPC_VERSION,
        id,
        error: JsonRpcErrorBody { code, message },
    };
    serde_json::to_string(&response).ok()
}

#[cfg(test)]
mod control_rpc_codec {
    use std::error::Error;

    use serde_json::Value;
    use serde_json::json;

    use super::ControlAction;
    use super::encode_control_command;
    use super::handle_incoming_message;
    use crate::mailbox::domain::AppIdentity;
    use crate::mailbox::domain::DeviceId;
    use crate::mailbox::domain::MailboxId;
    use crate::mailbox::domain::PairingChallengeId;
    use crate::mailbox::domain::PluginControlCommand;
    use crate::mailbox::domain::SessionId;
    use crate::mailbox::domain::SessionRejection;
    use crate::mailbox::wire::{
        ERROR_CODE_INVALID_REQUEST, ERROR_CODE_METHOD_NOT_FOUND, ERROR_CODE_PARSE_ERROR,
    };

    fn read_reply(raw: &str) -> Result<Value, Box<dyn Error>> {
        let Some(ControlAction::Reply(reply)) = handle_incoming_message(raw) else {
            return Err("expected reply".into());
        };
        Ok(serde_json::from_str(&reply)?)
    }

    #[test]
    fn should_encode_app_connect_notification_with_device_id() -> Result<(), Box<dyn Error>> {
        let command = PluginControlCommand::AppConnect {
            session_id: SessionId::new("sess-123")?,
            mailbox_id: MailboxId::new("mb-456")?,
            identity: AppIdentity::Device(DeviceId::new("dev-789")?),
        };
        let expected = json!({
            "jsonrpc": "2.0",
            "method": "app_connect",
            "params": {
                "session_id": "sess-123",
                "mailbox_id": "mb-456",
                "device_id": "dev-789"
            }
        });

        let encoded = encode_control_command(&command)?;
        let actual: Value = serde_json::from_str(&encoded)?;

        assert_eq!(actual, expected);
        Ok(())
    }

    #[test]
    fn should_encode_app_connect_notification_with_pairing_challenge_id()
    -> Result<(), Box<dyn Error>> {
        let command = PluginControlCommand::AppConnect {
            session_id: SessionId::new("sess-pair")?,
            mailbox_id: MailboxId::new("mb-pair")?,
            identity: AppIdentity::PairingChallenge(PairingChallengeId::new("code-1")?),
        };
        let expected = json!({
            "jsonrpc": "2.0",
            "method": "app_connect",
            "params": {
                "session_id": "sess-pair",
                "mailbox_id": "mb-pair",
                "challenge_id": "code-1"
            }
        });

        let encoded = encode_control_command(&command)?;
        let actual: Value = serde_json::from_str(&encoded)?;

        assert_eq!(actual, expected);
        Ok(())
    }

    #[test]
    fn should_reply_ok_to_ping_request() -> Result<(), Box<dyn Error>> {
        let raw = r#"{"jsonrpc":"2.0","id":42,"method":"ping"}"#;
        let expected = json!({
            "jsonrpc": "2.0",
            "id": 42,
            "result": { "ok": true }
        });

        let actual = read_reply(raw)?;

        assert_eq!(actual, expected);
        Ok(())
    }

    #[test]
    fn should_reply_method_not_found_for_unknown_request() -> Result<(), Box<dyn Error>> {
        let raw = r#"{"jsonrpc":"2.0","id":"req-1","method":"unknown_rpc"}"#;
        let expected = json!({
            "jsonrpc": "2.0",
            "id": "req-1",
            "error": {
                "code": ERROR_CODE_METHOD_NOT_FOUND,
                "message": "method not found"
            }
        });

        let actual = read_reply(raw)?;

        assert_eq!(actual, expected);
        Ok(())
    }

    #[test]
    fn should_decode_app_reject_notifications_for_each_reason() -> Result<(), Box<dyn Error>> {
        for (reason, expected) in [
            ("unauthorized", SessionRejection::Unauthorized),
            ("busy", SessionRejection::Busy),
        ] {
            let raw = json!({
                "jsonrpc": "2.0",
                "method": "app_reject",
                "params": { "session_id": "sess-123", "reason": reason }
            })
            .to_string();

            let Some(ControlAction::Reject {
                session_id,
                rejection,
            }) = handle_incoming_message(&raw)
            else {
                return Err(format!("expected rejection for reason '{reason}'").into());
            };

            assert_eq!(
                (session_id, rejection),
                (SessionId::new("sess-123")?, expected)
            );
        }
        Ok(())
    }

    #[test]
    fn should_ignore_malformed_app_reject_notifications() {
        for params in [
            json!({ "session_id": "sess-123", "reason": "bored" }),
            json!({ "session_id": "sess-123", "reason": {"busy": null} }),
            json!({ "session_id": "bad id", "reason": "busy" }),
            json!({ "session_id": "sess-123" }),
            json!({ "session_id": "sess-123", "reason": "busy", "extra": true }),
            json!(["sess-123", "busy"]),
        ] {
            let raw =
                json!({ "jsonrpc": "2.0", "method": "app_reject", "params": params }).to_string();

            assert!(
                handle_incoming_message(&raw).is_none(),
                "expected '{raw}' to be ignored"
            );
        }
    }

    #[test]
    fn should_treat_missing_and_null_grants_as_new_enrollments() {
        let fid = "c1234567890123456789-_";
        let nonce = "A".repeat(43);
        for params in [
            json!({"device_id":"dev-1", "fid":fid, "request_id":nonce}),
            json!({"device_id":"dev-1", "fid":fid, "request_id":nonce, "grant":null}),
        ] {
            let raw = json!({"jsonrpc":"2.0", "id":1, "method":"begin_push", "params":params});
            assert!(matches!(
                handle_incoming_message(&raw.to_string()),
                Some(ControlAction::Push {
                    request: super::Request::Begin { grant: None, .. },
                    ..
                })
            ));
        }
    }

    #[test]
    fn should_reply_method_not_found_when_app_reject_is_sent_as_a_request()
    -> Result<(), Box<dyn Error>> {
        let raw = json!({
            "jsonrpc": "2.0",
            "id": 7,
            "method": "app_reject",
            "params": { "session_id": "sess-123", "reason": "busy" }
        })
        .to_string();
        let expected = json!({
            "jsonrpc": "2.0",
            "id": 7,
            "error": {
                "code": ERROR_CODE_METHOD_NOT_FOUND,
                "message": "method not found"
            }
        });

        let actual = read_reply(&raw)?;

        assert_eq!(actual, expected);
        Ok(())
    }

    #[test]
    fn should_not_reply_to_jsonrpc_notifications() {
        let raw = r#"{"jsonrpc":"2.0","method":"unknown_notification"}"#;

        let reply = handle_incoming_message(raw);

        assert!(reply.is_none());
    }

    #[test]
    fn should_reply_parse_error_for_malformed_json() -> Result<(), Box<dyn Error>> {
        let expected = json!({
            "jsonrpc": "2.0",
            "id": null,
            "error": {
                "code": ERROR_CODE_PARSE_ERROR,
                "message": "parse error"
            }
        });

        let actual = read_reply("{not valid json")?;

        assert_eq!(actual, expected);
        Ok(())
    }

    #[test]
    fn should_reply_invalid_request_for_non_jsonrpc_payload() -> Result<(), Box<dyn Error>> {
        let expected = json!({
            "jsonrpc": "2.0",
            "id": null,
            "error": {
                "code": ERROR_CODE_INVALID_REQUEST,
                "message": "invalid request"
            }
        });

        for raw in [
            "[]",
            r#"{"jsonrpc":"1.0","id":1,"method":"ping"}"#,
            r#"{"jsonrpc":"2.0","id":1}"#,
            r#"{"jsonrpc":"2.0","id":{"bad":true},"method":"ping"}"#,
        ] {
            let actual = read_reply(raw)?;
            assert_eq!(actual, expected, "unexpected response for payload '{raw}'");
        }
        Ok(())
    }
}
