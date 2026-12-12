use axum::body::Bytes;
use base64::engine::general_purpose::URL_SAFE_NO_PAD;
use serde::Serialize;
use sha2::Sha256;

use crate::push::domain::{Kind, Push};

#[derive(Serialize)]
struct Request<'a> {
    message: Message<'a>,
}

#[derive(Serialize)]
#[serde(rename_all = "lowercase")]
enum Target<'a> {
    Fid(&'a str),
    Token(&'a str),
}

#[derive(Serialize)]
struct Message<'a> {
    #[serde(flatten)]
    target: Target<'a>,
    data: Data<'a>,
    android: Android,
    apns: Apns<'a>,
}

#[derive(Serialize)]
struct Data<'a> {
    conversation_id: &'a str,
    kind: &'static str,
    #[serde(skip_serializing_if = "Option::is_none")]
    preview: Option<&'a str>,
    tag: &'a str,
}

#[derive(Serialize)]
struct Android {
    priority: &'static str,
}

#[derive(Serialize)]
struct Apns<'a> {
    headers: Headers<'a>,
    payload: Payload,
}

#[derive(Serialize)]
struct Headers<'a> {
    #[serde(rename = "apns-collapse-id")]
    collapse_id: &'a str,
    #[serde(rename = "apns-priority")]
    priority: &'static str,
    #[serde(rename = "apns-push-type")]
    push_type: &'static str,
}

#[derive(Serialize)]
struct Payload {
    aps: Aps,
}

#[derive(Serialize)]
#[serde(rename_all = "kebab-case")]
struct Aps {
    alert: Alert,
    mutable_content: u8,
    sound: &'static str,
}

#[derive(Serialize)]
struct Alert {
    title: &'static str,
    body: &'static str,
}

pub(super) fn encode(push: &Push) -> Result<Bytes, serde_json::Error> {
    use base64::Engine;
    use sha2::Digest;

    let tag = URL_SAFE_NO_PAD.encode(Sha256::digest(&push.conversation_id));
    let alert = Alert {
        title: "Hermes",
        body: match push.kind {
            Kind::Reply => "New reply",
            Kind::Waiting => "Waiting for your answer",
            Kind::Inbox => "New in your Inbox",
            Kind::Failure => "Something went wrong",
            Kind::QuestionTimeout => "The question timed out",
            Kind::ApprovalTimeout => "The approval timed out",
        },
    };
    let message = Message {
        target: push
            .token
            .strip_prefix("fid/")
            .map_or(Target::Token(&push.token), Target::Fid),
        data: Data {
            conversation_id: &push.conversation_id,
            kind: push.kind.as_str(),
            preview: push.preview.as_deref(),
            tag: &tag,
        },
        android: Android { priority: "HIGH" },
        apns: Apns {
            headers: Headers {
                collapse_id: &tag,
                priority: "10",
                push_type: "alert",
            },
            payload: Payload {
                aps: Aps {
                    alert,
                    mutable_content: 1,
                    sound: "default",
                },
            },
        },
    };
    serde_json::to_vec(&Request { message }).map(Bytes::from)
}

#[cfg(test)]
mod fcm_message {
    use std::error::Error;

    use serde_json::{Value, json};

    use super::encode;
    use crate::push::domain::{Kind, Push};

    #[test]
    fn should_target_an_installation_without_sending_a_legacy_token() -> Result<(), Box<dyn Error>>
    {
        let push = Push::new(
            "fid/c123456789012345678901".into(),
            "thread".into(),
            Kind::Reply,
            None,
        )
        .ok_or("invalid installation push")?;
        let body: Value = serde_json::from_slice(&encode(&push)?)?;
        let message = body.get("message").ok_or("missing message")?;
        assert_eq!(
            message.get("fid").and_then(Value::as_str),
            Some("c123456789012345678901")
        );
        assert!(message.get("token").is_none());
        Ok(())
    }

    #[test]
    fn should_send_an_encrypted_preview_as_android_data_and_a_mutable_apple_alert()
    -> Result<(), Box<dyn Error>> {
        let push = Push::new(
            "device:token".into(),
            "abc".into(),
            Kind::Waiting,
            Some("AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8".into()),
        )
        .ok_or("invalid example push")?;
        let expected = json!({
            "message": {
                "token": "device:token",
                "data": {
                    "conversation_id": "abc",
                    "kind": "waiting",
                    "preview": "AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8",
                    "tag": "ungWv48Bz-pBQUDeXa4iI7ADYaOWF3qctBD_YfIAFa0"
                },
                "android": { "priority": "HIGH" },
                "apns": {
                    "headers": {
                        "apns-collapse-id": "ungWv48Bz-pBQUDeXa4iI7ADYaOWF3qctBD_YfIAFa0",
                        "apns-priority": "10",
                        "apns-push-type": "alert"
                    },
                    "payload": {
                        "aps": {
                            "alert": { "title": "Hermes", "body": "Waiting for your answer" },
                            "mutable-content": 1,
                            "sound": "default"
                        }
                    }
                }
            }
        });

        let actual: Value = serde_json::from_slice(&encode(&push)?)?;

        assert_eq!(actual, expected);
        Ok(())
    }

    #[test]
    fn should_replace_the_waiting_alert_on_timeout_even_without_a_preview()
    -> Result<(), Box<dyn Error>> {
        for (kind, name, body) in [
            (
                Kind::QuestionTimeout,
                "question_timeout",
                "The question timed out",
            ),
            (
                Kind::ApprovalTimeout,
                "approval_timeout",
                "The approval timed out",
            ),
        ] {
            let push = Push::new("device:token".into(), "abc".into(), kind, None)
                .ok_or("invalid timeout push")?;
            let expected = json!({
                "conversation_id": "abc",
                "kind": name,
                "tag": "ungWv48Bz-pBQUDeXa4iI7ADYaOWF3qctBD_YfIAFa0"
            });

            let actual: Value = serde_json::from_slice(&encode(&push)?)?;

            assert_eq!(actual.pointer("/message/data"), Some(&expected));
            assert_eq!(
                actual.pointer("/message/apns/headers/apns-collapse-id"),
                expected.get("tag")
            );
            assert_eq!(
                actual.pointer("/message/apns/payload/aps/alert/body"),
                Some(&json!(body))
            );
        }
        Ok(())
    }
}
