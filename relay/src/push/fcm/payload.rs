use std::time::SystemTime;

use axum::body::Bytes;
use base64::engine::general_purpose::URL_SAFE_NO_PAD;
use serde::Serialize;
use sha2::Sha256;

use crate::push::domain::{Challenge, Kind, Notification, Push};

const NOTIFICATION_TTL_SECONDS: u64 = 300;

#[derive(Serialize)]
struct Request<'a> {
    message: Message<'a>,
}

#[derive(Serialize)]
struct Message<'a> {
    fid: &'a str,
    data: Data<'a>,
    android: Android<'a>,
    apns: Apns<'a>,
}

#[derive(Serialize)]
#[serde(untagged)]
enum Data<'a> {
    Notification {
        pairing: &'a str,
        conversation_id: &'a str,
        kind: &'static str,
        #[serde(skip_serializing_if = "Option::is_none")]
        message_id: Option<&'a str>,
        #[serde(skip_serializing_if = "Option::is_none")]
        preview: Option<&'a str>,
        #[serde(skip_serializing_if = "Option::is_none")]
        tag: Option<&'a str>,
    },
    Challenge {
        push_request: &'a str,
        challenge: &'a str,
        binding: &'a str,
    },
}

#[derive(Serialize)]
struct Android<'a> {
    priority: &'static str,
    ttl: &'a str,
}

#[derive(Serialize)]
struct Apns<'a> {
    headers: Headers<'a>,
    payload: Payload,
}

#[derive(Serialize)]
struct Headers<'a> {
    #[serde(rename = "apns-collapse-id", skip_serializing_if = "Option::is_none")]
    collapse_id: Option<&'a str>,
    #[serde(rename = "apns-priority")]
    priority: &'static str,
    #[serde(rename = "apns-push-type")]
    push_type: &'static str,
    #[serde(rename = "apns-expiration")]
    expiration: &'a str,
}

#[derive(Serialize)]
struct Payload {
    aps: Aps,
}

#[derive(Serialize)]
#[serde(untagged, rename_all_fields = "kebab-case")]
enum Aps {
    Visible {
        alert: Alert,
        mutable_content: u8,
        sound: &'static str,
    },
    Background {
        content_available: u8,
    },
}

#[derive(Serialize)]
struct Alert {
    title: &'static str,
    body: &'static str,
}

pub(super) fn encode(push: &Push, now: SystemTime) -> Result<Bytes, serde_json::Error> {
    match push {
        Push::Notification(notification) => encode_notification(notification, now),
        Push::Challenge(challenge) => encode_challenge(challenge),
    }
}

fn encode_challenge(push: &Challenge) -> Result<Bytes, serde_json::Error> {
    let data = Data::Challenge {
        push_request: &push.push_request,
        challenge: &push.challenge,
        binding: &push.binding,
    };
    encode_background(&push.fid, data, "0s", "0")
}

fn encode_background(
    fid: &str,
    data: Data<'_>,
    ttl: &str,
    expiration: &str,
) -> Result<Bytes, serde_json::Error> {
    let message = Message {
        fid,
        data,
        android: Android {
            priority: "NORMAL",
            ttl,
        },
        apns: Apns {
            headers: Headers {
                collapse_id: None,
                priority: "5",
                push_type: "background",
                expiration,
            },
            payload: Payload {
                aps: Aps::Background {
                    content_available: 1,
                },
            },
        },
    };
    serde_json::to_vec(&Request { message }).map(Bytes::from)
}

fn encode_notification(push: &Notification, now: SystemTime) -> Result<Bytes, serde_json::Error> {
    use base64::Engine;
    use sha2::Digest;

    let timestamp = now
        .duration_since(SystemTime::UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs();
    let expiration = (timestamp + NOTIFICATION_TTL_SECONDS).to_string();
    let ttl = format!("{NOTIFICATION_TTL_SECONDS}s");
    let message_id = push.message_id.map(|id| id.to_string());
    let data = |tag, preview| Data::Notification {
        pairing: &push.pairing,
        conversation_id: &push.conversation_id,
        kind: push.kind.as_str(),
        message_id: message_id.as_deref(),
        preview,
        tag,
    };
    let body = match push.kind {
        Kind::Read => return encode_background(&push.fid, data(None, None), &ttl, &expiration),
        Kind::Reply => "New reply",
        Kind::Waiting => "Waiting for your answer",
        Kind::Inbox => "New in your Inbox",
        Kind::Failure => "Something went wrong",
        Kind::QuestionTimeout => "The question timed out",
        Kind::ApprovalTimeout => "The approval timed out",
    };
    let tag = URL_SAFE_NO_PAD.encode(Sha256::digest(&push.conversation_id));
    let reply_tag = message_id.as_ref().map(|id| {
        let digest = Sha256::new()
            .chain_update(&push.pairing)
            .chain_update(b"\n")
            .chain_update(&push.conversation_id)
            .chain_update(b"\n")
            .chain_update(id)
            .finalize();
        URL_SAFE_NO_PAD.encode(digest)
    });
    let message = Message {
        fid: &push.fid,
        data: data(Some(&tag), push.preview.as_deref()),
        android: Android {
            priority: "HIGH",
            ttl: &ttl,
        },
        apns: Apns {
            headers: Headers {
                collapse_id: Some(reply_tag.as_deref().unwrap_or(&tag)),
                priority: "10",
                push_type: "alert",
                expiration: &expiration,
            },
            payload: Payload {
                aps: Aps::Visible {
                    alert: Alert {
                        title: "Hermes",
                        body,
                    },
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
    use std::time::{Duration, SystemTime};

    use serde_json::{Value, json};

    use super::encode;
    use crate::push::domain::{Challenge, Kind, Notification, Push, valid_content};

    const FID: &str = "c123456789012345678901";
    const PAIRING: &str = "X48E9qOokqqrvdts8nOJRJN3OWDUoyWxBf7kbu9DBPE";

    #[test]
    fn should_send_only_a_silent_challenge_without_offline_delivery() -> Result<(), Box<dyn Error>>
    {
        let push = Push::Challenge(Challenge {
            fid: FID.into(),
            push_request: "AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8".into(),
            challenge: "ungWv48Bz-pBQUDeXa4iI7ADYaOWF3qctBD_YfIAFa0".into(),
            binding: "47DEQpj8HBSa-_TImW-5JCeuQeRkm5NMpJWZG3hSuFU".into(),
        });
        let expected = json!({
            "message": {
                "fid": FID,
                "data": {
                    "push_request": "AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8",
                    "challenge": "ungWv48Bz-pBQUDeXa4iI7ADYaOWF3qctBD_YfIAFa0",
                    "binding": "47DEQpj8HBSa-_TImW-5JCeuQeRkm5NMpJWZG3hSuFU"
                },
                "android": { "priority": "NORMAL", "ttl": "0s" },
                "apns": {
                    "headers": {
                        "apns-priority": "5",
                        "apns-push-type": "background",
                        "apns-expiration": "0"
                    },
                    "payload": { "aps": { "content-available": 1 } }
                }
            }
        });

        let actual: Value = serde_json::from_slice(&encode(&push, SystemTime::UNIX_EPOCH)?)?;

        assert_eq!(actual, expected);
        Ok(())
    }

    #[test]
    fn should_send_an_encrypted_preview_as_android_data_and_a_mutable_apple_alert()
    -> Result<(), Box<dyn Error>> {
        let now = SystemTime::UNIX_EPOCH + Duration::from_secs(1_700_000_000);
        let push = Push::Notification(Notification {
            fid: FID.into(),
            pairing: PAIRING.into(),
            conversation_id: "abc".into(),
            kind: Kind::Waiting,
            message_id: None,
            preview: Some("AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8".into()),
        });
        let expected = json!({
            "message": {
                "fid": FID,
                "data": {
                    "pairing": PAIRING,
                    "conversation_id": "abc",
                    "kind": "waiting",
                    "preview": "AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8",
                    "tag": "ungWv48Bz-pBQUDeXa4iI7ADYaOWF3qctBD_YfIAFa0"
                },
                "android": { "priority": "HIGH", "ttl": "300s" },
                "apns": {
                    "headers": {
                        "apns-collapse-id": "ungWv48Bz-pBQUDeXa4iI7ADYaOWF3qctBD_YfIAFa0",
                        "apns-priority": "10",
                        "apns-push-type": "alert",
                        "apns-expiration": "1700000300"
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

        let actual: Value = serde_json::from_slice(&encode(&push, now)?)?;

        assert_eq!(actual, expected);
        Ok(())
    }

    #[test]
    fn should_send_offline_read_progress_without_an_alert_or_preview() -> Result<(), Box<dyn Error>>
    {
        let push = Push::Notification(Notification {
            fid: FID.into(),
            pairing: PAIRING.into(),
            conversation_id: "abc".into(),
            kind: Kind::Read,
            message_id: Some(i64::MAX),
            preview: None,
        });
        let expected = json!({
            "message": {
                "fid": FID,
                "data": {
                    "pairing": PAIRING,
                    "conversation_id": "abc",
                    "kind": "read",
                    "message_id": "9223372036854775807"
                },
                "android": { "priority": "NORMAL", "ttl": "300s" },
                "apns": {
                    "headers": {
                        "apns-priority": "5",
                        "apns-push-type": "background",
                        "apns-expiration": "1700000300"
                    },
                    "payload": { "aps": { "content-available": 1 } }
                }
            }
        });
        let now = SystemTime::UNIX_EPOCH + Duration::from_secs(1_700_000_000);

        let actual: Value = serde_json::from_slice(&encode(&push, now)?)?;

        assert_eq!(actual, expected);
        Ok(())
    }

    #[test]
    fn should_scope_apple_reply_identifiers_to_the_pairing_conversation_and_message()
    -> Result<(), Box<dyn Error>> {
        let push = Push::Notification(Notification {
            fid: FID.into(),
            pairing: PAIRING.into(),
            conversation_id: "abc".into(),
            kind: Kind::Reply,
            message_id: Some(i64::MAX),
            preview: Some("AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8".into()),
        });
        let expected = json!({
            "pairing": PAIRING,
            "conversation_id": "abc",
            "kind": "reply",
            "message_id": "9223372036854775807",
            "preview": "AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8",
            "tag": "ungWv48Bz-pBQUDeXa4iI7ADYaOWF3qctBD_YfIAFa0"
        });

        let actual: Value = serde_json::from_slice(&encode(&push, SystemTime::UNIX_EPOCH)?)?;

        assert_eq!(actual.pointer("/message/data"), Some(&expected));
        assert_eq!(
            actual.pointer("/message/apns/headers/apns-collapse-id"),
            Some(&json!("qbxt-QVJ76jcBxBZEYTywmn2gMga-fAW-m9lzkKqMwU"))
        );
        assert_eq!(
            actual.pointer("/message/apns/payload/aps/alert/body"),
            Some(&json!("New reply"))
        );
        Ok(())
    }

    #[test]
    fn should_fit_the_largest_preview_and_destination_within_four_kibibytes()
    -> Result<(), Box<dyn Error>> {
        let notification = Notification {
            fid: FID.into(),
            pairing: PAIRING.into(),
            conversation_id: "a".repeat(128),
            kind: Kind::Reply,
            message_id: Some(i64::MAX),
            preview: Some("_".repeat(3000)),
        };
        assert!(valid_content(
            &notification.conversation_id,
            notification.kind,
            notification.message_id,
            notification.preview.as_deref()
        ));
        let now = SystemTime::UNIX_EPOCH + Duration::from_secs(1_700_000_000);

        let body = encode(&Push::Notification(notification), now)?;

        assert!(body.len() <= 4096, "encoded {} bytes", body.len());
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
            let push = Push::Notification(Notification {
                fid: FID.into(),
                pairing: PAIRING.into(),
                conversation_id: "abc".into(),
                kind,
                message_id: None,
                preview: None,
            });
            let expected = json!({
                "pairing": PAIRING,
                "conversation_id": "abc",
                "kind": name,
                "tag": "ungWv48Bz-pBQUDeXa4iI7ADYaOWF3qctBD_YfIAFa0"
            });

            let actual: Value = serde_json::from_slice(&encode(&push, SystemTime::UNIX_EPOCH)?)?;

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
