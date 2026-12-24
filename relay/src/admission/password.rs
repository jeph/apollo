use std::ffi::OsString;
use std::fmt;
use std::sync::Arc;

use aws_lc_rs::constant_time;
use axum::extract::{Extension, Request, State};
use axum::http::{HeaderMap, StatusCode};
use axum::middleware::Next;
use axum::response::{IntoResponse, Response};
use base64::Engine;
use base64::engine::general_purpose::URL_SAFE_NO_PAD;

use super::Connection;
use crate::config::ConfigError;

pub(crate) const PASSWORD_HEADER: &str = "apollo-relay-password";

pub struct RelayPassword {
    encoded: String,
}

impl RelayPassword {
    pub fn from_env_value(raw: Option<OsString>) -> Result<Option<Self>, ConfigError> {
        let raw = raw
            .unwrap_or_default()
            .into_string()
            .map_err(|_| ConfigError::InvalidPassword)?;
        let password = raw.trim();
        Ok((!password.is_empty()).then(|| Self {
            encoded: URL_SAFE_NO_PAD.encode(password),
        }))
    }

    fn accepts(&self, headers: &HeaderMap) -> bool {
        headers.get(PASSWORD_HEADER).is_some_and(|value| {
            constant_time::verify_slices_are_equal(value.as_bytes(), self.encoded.as_bytes())
                .is_ok()
        })
    }
}

impl fmt::Debug for RelayPassword {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("RelayPassword").finish_non_exhaustive()
    }
}

pub(crate) async fn require(
    State(password): State<Arc<RelayPassword>>,
    Extension(connection): Extension<Connection>,
    request: Request,
    next: Next,
) -> Response {
    if !password.accepts(request.headers()) {
        connection.password_rejected();
        return StatusCode::UNAUTHORIZED.into_response();
    }
    next.run(request).await
}

#[cfg(test)]
mod relay_password {
    use std::error::Error;

    use super::*;

    fn password(raw: &str) -> Result<RelayPassword, Box<dyn Error>> {
        RelayPassword::from_env_value(Some(raw.into()))?.ok_or_else(|| "expected a password".into())
    }

    #[test]
    fn should_leave_the_relay_open_when_unset_or_blank() -> Result<(), ConfigError> {
        for raw in [None, Some(""), Some(" \n")] {
            assert!(RelayPassword::from_env_value(raw.map(OsString::from))?.is_none());
        }
        Ok(())
    }

    #[cfg(unix)]
    #[test]
    fn should_refuse_to_start_open_when_the_password_is_not_unicode() {
        use std::os::unix::ffi::OsStringExt;

        let actual = RelayPassword::from_env_value(Some(OsString::from_vec(vec![0xff])));

        assert_eq!(actual.err(), Some(ConfigError::InvalidPassword));
    }

    #[test]
    fn should_accept_only_the_exact_encoded_password() -> Result<(), Box<dyn Error>> {
        let password = password(" pässword &=+/🔑\n")?;
        let encoded = URL_SAFE_NO_PAD.encode("pässword &=+/🔑");
        let truncated = encoded.get(..encoded.len() - 1).ok_or("empty password")?;

        for (value, expected) in [
            (encoded.as_str(), true),
            (truncated, false),
            ("", false),
            ("password", false),
        ] {
            let headers = HeaderMap::from_iter([(PASSWORD_HEADER.parse()?, value.parse()?)]);
            assert_eq!(password.accepts(&headers), expected, "{value}");
        }
        assert!(!password.accepts(&HeaderMap::new()));
        Ok(())
    }

    #[test]
    fn should_hide_the_password_from_debug_output() -> Result<(), Box<dyn Error>> {
        let password = password("hunter2")?;

        assert_eq!(format!("{password:?}"), "RelayPassword { .. }");
        Ok(())
    }
}
