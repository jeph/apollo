mod payload;

use std::fmt;
use std::pin::Pin;
use std::sync::Arc;
use std::time::{Duration, SystemTime};

use axum::body::Bytes;
use reqwest::header::{CONTENT_TYPE, RETRY_AFTER};
use reqwest::{Client, Response, StatusCode};
use serde_json::Value;
use tokio::time;

use super::auth::{AuthError, GoogleAuth};
use super::domain::{Delivery, Push, PushSender};

const MAX_RETRY_DELAY: Duration = Duration::from_secs(2);
const BACKOFF: [Duration; 2] = [Duration::from_secs(1), MAX_RETRY_DELAY];
const FCM_ERROR: &str = "type.googleapis.com/google.firebase.fcm.v1.FcmError";

pub(super) struct FcmSender {
    client: Client,
    auth: GoogleAuth,
    endpoint: String,
}

impl fmt::Debug for FcmSender {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("FcmSender").finish_non_exhaustive()
    }
}

enum Retry {
    Refresh(Arc<str>),
    Transient(Duration),
}

impl FcmSender {
    pub(super) fn new(client: Client, auth: GoogleAuth, project_id: &str) -> Self {
        Self {
            client,
            auth,
            endpoint: format!("https://fcm.googleapis.com/v1/projects/{project_id}/messages:send"),
        }
    }

    async fn deliver(&self, body: Bytes) -> Delivery {
        let mut backoff = BACKOFF.into_iter();
        let mut refreshed = false;
        loop {
            match self.post(body.clone()).await {
                Ok(delivery) => return delivery,
                Err(Retry::Refresh(token)) => {
                    if refreshed {
                        return Delivery::Failed;
                    }
                    refreshed = true;
                    self.auth.invalidate(&token).await;
                }
                Err(Retry::Transient(minimum)) => {
                    let Some(delay) = backoff.next() else {
                        return Delivery::Failed;
                    };
                    time::sleep(delay.max(minimum)).await;
                }
            }
        }
    }

    async fn post(&self, body: Bytes) -> Result<Delivery, Retry> {
        let token = match self.auth.access_token().await {
            Ok(token) => token,
            Err(AuthError::Transient) => return Err(Retry::Transient(Duration::ZERO)),
            Err(AuthError::Permanent) => return Ok(Delivery::Failed),
        };
        let response = self
            .client
            .post(&self.endpoint)
            .bearer_auth(token.as_ref())
            .header(CONTENT_TYPE, "application/json")
            .body(body)
            .send()
            .await;
        match response {
            Ok(response) => classify(response, token).await,
            Err(error) if error.is_builder() => Ok(Delivery::Failed),
            Err(_) => Err(Retry::Transient(Duration::ZERO)),
        }
    }
}

impl PushSender for FcmSender {
    fn send(&self, push: Push) -> Pin<Box<dyn Future<Output = Delivery> + Send + '_>> {
        let body = payload::encode(&push, SystemTime::now());
        Box::pin(async move {
            let Ok(body) = body else {
                return Delivery::Failed;
            };
            self.deliver(body).await
        })
    }
}

async fn classify(response: Response, token: Arc<str>) -> Result<Delivery, Retry> {
    match response.status() {
        status if status.is_success() => Ok(Delivery::Sent),
        StatusCode::UNAUTHORIZED => {
            if has_fcm_error(response, "THIRD_PARTY_AUTH_ERROR").await {
                return Ok(Delivery::Failed);
            }
            Err(Retry::Refresh(token))
        }
        StatusCode::NOT_FOUND => {
            if has_fcm_error(response, "UNREGISTERED").await {
                return Ok(Delivery::Unregistered);
            }
            Ok(Delivery::Failed)
        }
        status if status.is_server_error() => {
            let Some(header) = response.headers().get(RETRY_AFTER) else {
                return Err(Retry::Transient(Duration::ZERO));
            };
            match header
                .to_str()
                .ok()
                .and_then(|value| retry_after(value, SystemTime::now()))
            {
                Some(delay) if delay <= MAX_RETRY_DELAY => Err(Retry::Transient(delay)),
                _ => Ok(Delivery::Failed),
            }
        }
        _ => Ok(Delivery::Failed),
    }
}

fn retry_after(value: &str, now: SystemTime) -> Option<Duration> {
    if let Ok(seconds) = value.parse() {
        return Some(Duration::from_secs(seconds));
    }
    let date = httpdate::parse_http_date(value).ok()?;
    Some(date.duration_since(now).unwrap_or_default())
}

async fn has_fcm_error(response: Response, code: &str) -> bool {
    let Ok(body) = response.json::<Value>().await else {
        return false;
    };
    body.pointer("/error/details")
        .and_then(Value::as_array)
        .is_some_and(|details| {
            details.iter().any(|detail| {
                detail.get("@type").and_then(Value::as_str) == Some(FCM_ERROR)
                    && detail.get("errorCode").and_then(Value::as_str) == Some(code)
            })
        })
}

#[cfg(test)]
mod fcm_delivery {
    use std::error::Error;
    use std::sync::Arc;
    use std::time::{Duration, SystemTime};

    use axum::http;
    use reqwest::StatusCode;
    use reqwest::header::RETRY_AFTER;
    use serde_json::json;

    use super::{Retry, classify, retry_after};
    use crate::push::domain::Delivery;

    #[tokio::test]
    async fn should_retire_an_unregistered_device_among_other_error_details()
    -> Result<(), Box<dyn Error>> {
        let body = json!({
            "error": {"details": [
                {"@type": "type.googleapis.com/google.rpc.ErrorInfo"},
                {"@type": "type.googleapis.com/google.firebase.fcm.v1.FcmError", "errorCode": "UNREGISTERED"}
            ]}
        });
        let response = http::Response::builder()
            .status(StatusCode::NOT_FOUND)
            .body(body.to_string())?;

        let result = classify(response.into(), Arc::from("bearer")).await;

        assert_eq!(result.ok(), Some(Delivery::Unregistered));
        Ok(())
    }

    #[tokio::test]
    async fn should_keep_the_device_for_a_missing_project_or_unrelated_error()
    -> Result<(), Box<dyn Error>> {
        for body in [
            "Not found",
            r#"{"error":{"message":"UNREGISTERED"}}"#,
            r#"{"error":{"details":[{"errorCode":"UNREGISTERED"}]}}"#,
            r#"{"error":{"details":[{"@type":"type.googleapis.com/google.rpc.ErrorInfo","errorCode":"UNREGISTERED"},{"@type":"type.googleapis.com/google.firebase.fcm.v1.FcmError","errorCode":"SENDER_ID_MISMATCH"}]}}"#,
        ] {
            let response = http::Response::builder()
                .status(StatusCode::NOT_FOUND)
                .body(body)?;

            let result = classify(response.into(), Arc::from("bearer")).await;

            assert_eq!(result.ok(), Some(Delivery::Failed), "{body}");
        }
        Ok(())
    }

    #[tokio::test]
    async fn should_keep_the_installation_when_fcm_rejects_the_payload()
    -> Result<(), Box<dyn Error>> {
        let body = json!({
            "error": {"details": [{
                "@type": "type.googleapis.com/google.firebase.fcm.v1.FcmError",
                "errorCode": "INVALID_ARGUMENT"
            }]}
        });
        let response = http::Response::builder()
            .status(StatusCode::BAD_REQUEST)
            .body(body.to_string())?;

        let result = classify(response.into(), Arc::from("bearer")).await;

        assert_eq!(result.ok(), Some(Delivery::Failed));
        Ok(())
    }

    #[tokio::test]
    async fn should_refresh_the_rejected_access_token_on_unauthorized() -> Result<(), Box<dyn Error>>
    {
        let response = http::Response::builder()
            .status(StatusCode::UNAUTHORIZED)
            .body("")?;

        let result = classify(response.into(), Arc::from("stale")).await;

        assert!(matches!(result, Err(Retry::Refresh(token)) if token.as_ref() == "stale"));
        Ok(())
    }

    #[tokio::test]
    async fn should_not_refresh_a_google_token_for_an_apple_credentials_error()
    -> Result<(), Box<dyn Error>> {
        let body = json!({
            "error": {"details": [{
                "@type": "type.googleapis.com/google.firebase.fcm.v1.FcmError",
                "errorCode": "THIRD_PARTY_AUTH_ERROR"
            }]}
        });
        let response = http::Response::builder()
            .status(StatusCode::UNAUTHORIZED)
            .body(body.to_string())?;

        let result = classify(response.into(), Arc::from("bearer")).await;

        assert_eq!(result.ok(), Some(Delivery::Failed));
        Ok(())
    }

    #[tokio::test]
    async fn should_respect_short_retry_delays_for_server_errors() -> Result<(), Box<dyn Error>> {
        for status in [
            StatusCode::INTERNAL_SERVER_ERROR,
            StatusCode::SERVICE_UNAVAILABLE,
        ] {
            let response = http::Response::builder()
                .status(status)
                .header(RETRY_AFTER, "2")
                .body("")?;

            let result = classify(response.into(), Arc::from("bearer")).await;

            assert!(
                matches!(result, Err(Retry::Transient(delay)) if delay == Duration::from_secs(2))
            );
        }
        Ok(())
    }

    #[tokio::test]
    async fn should_give_up_when_a_server_requests_a_long_delay() -> Result<(), Box<dyn Error>> {
        let response = http::Response::builder()
            .status(StatusCode::SERVICE_UNAVAILABLE)
            .header(RETRY_AFTER, "120")
            .body("")?;

        let result = classify(response.into(), Arc::from("bearer")).await;

        assert_eq!(result.ok(), Some(Delivery::Failed));
        Ok(())
    }

    #[tokio::test]
    async fn should_give_up_on_quota_exhaustion_even_without_a_retry_header()
    -> Result<(), Box<dyn Error>> {
        let response = http::Response::builder()
            .status(StatusCode::TOO_MANY_REQUESTS)
            .body("")?;

        let result = classify(response.into(), Arc::from("bearer")).await;

        assert_eq!(result.ok(), Some(Delivery::Failed));
        Ok(())
    }

    #[test]
    fn should_honor_an_absolute_retry_time() {
        let now = SystemTime::UNIX_EPOCH + Duration::from_secs(8);

        let delay = retry_after("Thu, 01 Jan 1970 00:00:10 GMT", now);

        assert_eq!(delay, Some(Duration::from_secs(2)));
    }
}
