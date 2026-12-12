use serde::Serialize;
use serde_json::Value;

use crate::mailbox::domain::DeviceId;
use crate::mailbox::domain::PluginControlCommand;

pub const JSONRPC_VERSION: &str = "2.0";
pub const METHOD_APP_CONNECT: &str = "app_connect";
pub const METHOD_PING: &str = "ping";

pub const ERROR_CODE_PARSE_ERROR: i64 = -32700;
pub const ERROR_CODE_INVALID_REQUEST: i64 = -32600;
pub const ERROR_CODE_METHOD_NOT_FOUND: i64 = -32601;

#[derive(Debug, Serialize)]
struct AppConnectParams<'a> {
    #[serde(rename = "session_id")]
    session: &'a str,
    #[serde(rename = "mailbox_id")]
    mailbox: &'a str,
    #[serde(rename = "device_id")]
    device: Option<&'a str>,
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
struct PingResult {
    ok: bool,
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
            device_id,
        } => {
            let notification = JsonRpcNotification {
                jsonrpc: JSONRPC_VERSION,
                method: METHOD_APP_CONNECT,
                params: AppConnectParams {
                    session: session_id.as_str(),
                    mailbox: mailbox_id.as_str(),
                    device: device_id.as_ref().map(DeviceId::as_str),
                },
            };
            serde_json::to_string(&notification)
        }
    }
}

#[must_use]
pub fn handle_incoming_message(raw: &str) -> Option<String> {
    let Ok(value) = serde_json::from_str::<Value>(raw) else {
        return encode_error(Value::Null, ERROR_CODE_PARSE_ERROR, "parse error");
    };

    let Some(object) = value.as_object() else {
        return encode_error(Value::Null, ERROR_CODE_INVALID_REQUEST, "invalid request");
    };

    let version_ok = object
        .get("jsonrpc")
        .and_then(Value::as_str)
        .is_some_and(|version| version == JSONRPC_VERSION);
    let Some(method) = object.get("method").and_then(Value::as_str) else {
        return encode_error(Value::Null, ERROR_CODE_INVALID_REQUEST, "invalid request");
    };
    if !version_ok || method.is_empty() {
        return encode_error(Value::Null, ERROR_CODE_INVALID_REQUEST, "invalid request");
    }

    let id = match object.get("id") {
        None => return None,
        Some(raw_id) if is_valid_jsonrpc_id(raw_id) => raw_id.clone(),
        Some(_) => {
            return encode_error(Value::Null, ERROR_CODE_INVALID_REQUEST, "invalid request");
        }
    };

    if method == METHOD_PING {
        return encode_success(id, PingResult { ok: true });
    }

    encode_error(id, ERROR_CODE_METHOD_NOT_FOUND, "method not found")
}

fn is_valid_jsonrpc_id(value: &Value) -> bool {
    value.is_string() || value.is_number() || value.is_null()
}

fn encode_success<R: Serialize>(id: Value, result: R) -> Option<String> {
    let response = JsonRpcSuccessResponse {
        jsonrpc: JSONRPC_VERSION,
        id,
        result,
    };
    serde_json::to_string(&response).ok()
}

fn encode_error(id: Value, code: i64, message: &str) -> Option<String> {
    let response = JsonRpcErrorResponse {
        jsonrpc: JSONRPC_VERSION,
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

    use super::ERROR_CODE_INVALID_REQUEST;
    use super::ERROR_CODE_METHOD_NOT_FOUND;
    use super::ERROR_CODE_PARSE_ERROR;
    use super::encode_control_command;
    use super::handle_incoming_message;
    use crate::mailbox::domain::DeviceId;
    use crate::mailbox::domain::MailboxId;
    use crate::mailbox::domain::PluginControlCommand;
    use crate::mailbox::domain::SessionId;

    #[test]
    fn should_encode_app_connect_notification_with_device_id() -> Result<(), Box<dyn Error>> {
        let command = PluginControlCommand::AppConnect {
            session_id: SessionId::new("sess-123")?,
            mailbox_id: MailboxId::new("mb-456")?,
            device_id: Some(DeviceId::new("dev-789")?),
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
    fn should_encode_app_connect_notification_without_device_id() -> Result<(), Box<dyn Error>> {
        let command = PluginControlCommand::AppConnect {
            session_id: SessionId::new("sess-pair")?,
            mailbox_id: MailboxId::new("mb-pair")?,
            device_id: None,
        };
        let expected = json!({
            "jsonrpc": "2.0",
            "method": "app_connect",
            "params": {
                "session_id": "sess-pair",
                "mailbox_id": "mb-pair",
                "device_id": null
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

        let reply = handle_incoming_message(raw).ok_or("expected reply")?;
        let actual: Value = serde_json::from_str(&reply)?;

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

        let reply = handle_incoming_message(raw).ok_or("expected reply")?;
        let actual: Value = serde_json::from_str(&reply)?;

        assert_eq!(actual, expected);
        Ok(())
    }

    #[test]
    fn should_not_reply_to_jsonrpc_notifications() {
        let raw = r#"{"jsonrpc":"2.0","method":"unknown_notification"}"#;

        let reply = handle_incoming_message(raw);

        assert_eq!(reply, None);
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

        let reply = handle_incoming_message("{not valid json").ok_or("expected reply")?;
        let actual: Value = serde_json::from_str(&reply)?;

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
            let reply = handle_incoming_message(raw).ok_or("expected reply")?;
            let actual: Value = serde_json::from_str(&reply)?;
            assert_eq!(actual, expected, "unexpected response for payload '{raw}'");
        }
        Ok(())
    }
}
