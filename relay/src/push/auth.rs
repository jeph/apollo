use std::sync::Arc;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

use jsonwebtoken::{Algorithm, EncodingKey, Header};
use reqwest::Client;
use serde::{Deserialize, Serialize};
use tokio::sync::Mutex;

const TOKEN_URL: &str = "https://oauth2.googleapis.com/token";
const SCOPE: &str = "https://www.googleapis.com/auth/firebase.messaging";
const GRANT: &str = "urn:ietf:params:oauth:grant-type:jwt-bearer";
const REFRESH_MARGIN: Duration = Duration::from_secs(60);
const ASSERTION_LIFETIME: u64 = 3600;

#[derive(Serialize)]
struct Claims<'a> {
    iss: &'a str,
    scope: &'static str,
    aud: &'static str,
    iat: u64,
    exp: u64,
}

#[derive(Deserialize)]
struct TokenResponse {
    access_token: String,
    expires_in: u64,
}

struct CachedToken {
    value: Arc<str>,
    refresh_at: Instant,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(super) enum AuthError {
    Transient,
    Permanent,
}

pub(super) struct GoogleAuth {
    client: Client,
    email: String,
    key: EncodingKey,
    cache: Mutex<Option<CachedToken>>,
}

impl GoogleAuth {
    pub(super) fn new(client: Client, email: String, key: EncodingKey) -> Self {
        Self {
            client,
            email,
            key,
            cache: Mutex::new(None),
        }
    }

    pub(super) async fn access_token(&self) -> Result<Arc<str>, AuthError> {
        let mut cache = self.cache.lock().await;
        let now = Instant::now();
        if let Some(token) = cache.as_ref().filter(|token| now < token.refresh_at) {
            return Ok(Arc::clone(&token.value));
        }
        let fresh = self.exchange().await?;
        let lifetime = Duration::from_secs(fresh.expires_in.min(ASSERTION_LIFETIME));
        let value: Arc<str> = fresh.access_token.into();
        *cache = Some(CachedToken {
            value: Arc::clone(&value),
            refresh_at: now + lifetime.saturating_sub(REFRESH_MARGIN),
        });
        Ok(value)
    }

    pub(super) async fn invalidate(&self, rejected: &str) {
        let mut cache = self.cache.lock().await;
        if cache
            .as_ref()
            .is_some_and(|token| token.value.as_ref() == rejected)
        {
            *cache = None;
        }
    }

    async fn exchange(&self) -> Result<TokenResponse, AuthError> {
        let now = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map_err(|_| AuthError::Permanent)?
            .as_secs();
        let claims = Claims {
            iss: &self.email,
            scope: SCOPE,
            aud: TOKEN_URL,
            iat: now,
            exp: now + ASSERTION_LIFETIME,
        };
        let assertion = jsonwebtoken::encode(&Header::new(Algorithm::RS256), &claims, &self.key)
            .map_err(|_| AuthError::Permanent)?;
        let response = self
            .client
            .post(TOKEN_URL)
            .form(&[("grant_type", GRANT), ("assertion", assertion.as_str())])
            .send()
            .await
            .map_err(|_| AuthError::Transient)?;
        let status = response.status();
        if status.is_server_error() {
            return Err(AuthError::Transient);
        }
        if !status.is_success() {
            return Err(AuthError::Permanent);
        }
        let token: TokenResponse = response.json().await.map_err(|_| AuthError::Transient)?;
        if token.access_token.is_empty() || token.expires_in == 0 {
            return Err(AuthError::Permanent);
        }
        Ok(token)
    }
}
