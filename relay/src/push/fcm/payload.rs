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
        preview: Option<&'a str>,
        tag: &'a str,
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
    let message = Message {
        fid: &push.fid,
        data: Data::Challenge {
            push_request: &push.push_request,
            challenge: &push.challenge,
            binding: &push.binding,
        },
        android: Android {
            priority: "NORMAL",
            ttl: "0s",
        },
        apns: Apns {
            headers: Headers {
                collapse_id: None,
                priority: "5",
                push_type: "background",
                expiration: "0",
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

    let tag = URL_SAFE_NO_PAD.encode(Sha256::digest(&push.conversation_id));
    let timestamp = now
        .duration_since(SystemTime::UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs();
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
        fid: &push.fid,
        data: Data::Notification {
            pairing: &push.pairing,
            conversation_id: &push.conversation_id,
            kind: push.kind.as_str(),
            preview: push.preview.as_deref(),
            tag: &tag,
        },
        android: Android {
            priority: "HIGH",
            ttl: &format!("{NOTIFICATION_TTL_SECONDS}s"),
        },
        apns: Apns {
            headers: Headers {
                collapse_id: Some(&tag),
                priority: "10",
                push_type: "alert",
                expiration: &(timestamp + NOTIFICATION_TTL_SECONDS).to_string(),
            },
            payload: Payload {
                aps: Aps::Visible {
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
    fn should_fit_the_largest_preview_and_destination_within_four_kibibytes()
    -> Result<(), Box<dyn Error>> {
        let notification = Notification {
            fid: FID.into(),
            pairing: PAIRING.into(),
            conversation_id: "a".repeat(128),
            kind: Kind::QuestionTimeout,
            preview: Some("_".repeat(3000)),
        };
        assert!(valid_content(
            &notification.conversation_id,
            notification.kind,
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
