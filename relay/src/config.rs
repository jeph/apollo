use std::error::Error;
use std::fmt;
use std::net::AddrParseError;
use std::net::Ipv4Addr;
use std::net::SocketAddr;
use std::net::SocketAddrV4;
use std::time::Duration;

use crate::mailbox::domain::MailboxConfig;

pub const DEFAULT_BIND_ADDR: SocketAddr =
    SocketAddr::V4(SocketAddrV4::new(Ipv4Addr::LOCALHOST, 8080));
pub const DEV_DEFAULT_LOG_FILTER: &str = "apollo_relay=debug,info";
pub const PROD_DEFAULT_LOG_FILTER: &str = "info";

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum BuildProfile {
    Dev,
    Prod,
}

impl BuildProfile {
    #[must_use]
    pub const fn current() -> Self {
        if cfg!(debug_assertions) {
            Self::Dev
        } else {
            Self::Prod
        }
    }

    #[must_use]
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Dev => "dev",
            Self::Prod => "prod",
        }
    }

    #[must_use]
    pub const fn default_log_filter(self) -> &'static str {
        match self {
            Self::Dev => DEV_DEFAULT_LOG_FILTER,
            Self::Prod => PROD_DEFAULT_LOG_FILTER,
        }
    }
}

#[must_use]
pub fn resolve_log_filter(raw: Option<&str>, profile: BuildProfile) -> String {
    raw.map(str::trim)
        .filter(|value| !value.is_empty())
        .unwrap_or_else(|| profile.default_log_filter())
        .to_owned()
}

#[derive(Debug, Clone, PartialEq, Eq)]
#[must_use]
pub enum ConfigError {
    InvalidLimit(&'static str),
    InvalidPassword,
    InvalidBindAddress {
        raw_value: String,
        source: AddrParseError,
    },
}

impl fmt::Display for ConfigError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::InvalidLimit(key) => write!(f, "invalid relay limit for {key}"),
            Self::InvalidPassword => f.write_str("relay password must be valid UTF-8"),
            Self::InvalidBindAddress { raw_value, source } => {
                write!(f, "invalid bind address '{raw_value}': {source}")
            }
        }
    }
}

impl Error for ConfigError {
    fn source(&self) -> Option<&(dyn Error + 'static)> {
        match self {
            Self::InvalidBindAddress { source, .. } => Some(source),
            Self::InvalidLimit(_) | Self::InvalidPassword => None,
        }
    }
}

pub fn bind_address(raw: Option<&str>) -> Result<SocketAddr, ConfigError> {
    let Some(raw) = raw else {
        return Ok(DEFAULT_BIND_ADDR);
    };
    raw.parse()
        .map_err(|source| ConfigError::InvalidBindAddress {
            raw_value: raw.to_owned(),
            source,
        })
}

pub(crate) fn positive<T: std::str::FromStr + Default + PartialOrd>(
    key: &'static str,
    raw: &str,
) -> Result<T, ConfigError> {
    raw.trim()
        .parse()
        .ok()
        .filter(|n| *n > T::default())
        .ok_or(ConfigError::InvalidLimit(key))
}

const PING_INTERVAL_MS: &str = "RELAY_PING_INTERVAL_MS";

impl MailboxConfig {
    pub fn with_limits(
        mut self,
        get: impl Fn(&str) -> Option<String>,
    ) -> Result<Self, ConfigError> {
        for (key, field) in [
            (
                "RELAY_MAX_PENDING_PER_MAILBOX",
                &mut self.max_pending_sessions_per_mailbox,
            ),
            (
                "RELAY_MAX_SESSIONS_PER_MAILBOX",
                &mut self.max_sessions_per_mailbox,
            ),
        ] {
            if let Some(raw) = get(key) {
                *field = positive(key, &raw)?;
            }
        }
        for (key, field) in [
            ("RELAY_CONNECT_TIMEOUT_MS", &mut self.connect_timeout),
            ("RELAY_PROOF_TIMEOUT_MS", &mut self.proof_timeout),
            (PING_INTERVAL_MS, &mut self.ping_interval),
            ("RELAY_LIVENESS_TIMEOUT_MS", &mut self.liveness_timeout),
        ] {
            let Some(raw) = get(key) else { continue };
            *field = Duration::from_millis(u64::from(positive::<u32>(key, &raw)?));
            if key == PING_INTERVAL_MS {
                self.max_data_ping_interval = *field;
            }
        }
        if self.liveness_timeout <= self.ping_interval {
            return Err(ConfigError::InvalidLimit("RELAY_LIVENESS_TIMEOUT_MS"));
        }
        Ok(self)
    }
}

#[cfg(test)]
mod build_profile {
    use super::BuildProfile;
    use super::DEV_DEFAULT_LOG_FILTER;
    use super::PROD_DEFAULT_LOG_FILTER;
    use super::resolve_log_filter;

    #[test]
    fn should_use_verbose_logging_for_dev_profile() {
        assert_eq!(BuildProfile::Dev.as_str(), "dev");
        assert_eq!(
            BuildProfile::Dev.default_log_filter(),
            DEV_DEFAULT_LOG_FILTER
        );
    }

    #[test]
    fn should_use_info_logging_for_prod_profile() {
        assert_eq!(BuildProfile::Prod.as_str(), "prod");
        assert_eq!(
            BuildProfile::Prod.default_log_filter(),
            PROD_DEFAULT_LOG_FILTER
        );
    }

    #[test]
    fn should_fall_back_to_profile_default_when_log_filter_is_absent_or_blank() {
        assert_eq!(
            resolve_log_filter(None, BuildProfile::Dev),
            "apollo_relay=debug,info"
        );
        assert_eq!(resolve_log_filter(Some("   "), BuildProfile::Prod), "info");
    }

    #[test]
    fn should_trim_explicit_log_filter_override() {
        assert_eq!(
            resolve_log_filter(Some("  apollo_relay=trace,warn  "), BuildProfile::Prod),
            "apollo_relay=trace,warn"
        );
    }
}

#[cfg(test)]
mod server_config {
    use std::net::Ipv4Addr;
    use std::net::SocketAddr;
    use std::net::SocketAddrV4;
    use std::time::Duration;

    use super::ConfigError;
    use super::DEFAULT_BIND_ADDR;
    use super::bind_address;
    use crate::mailbox::domain::MailboxConfig;

    #[test]
    fn should_use_default_bind_address_when_value_is_absent() {
        assert_eq!(bind_address(None), Ok(DEFAULT_BIND_ADDR));
    }

    #[test]
    fn should_parse_valid_bind_address() {
        assert_eq!(
            bind_address(Some("0.0.0.0:9090")),
            Ok(SocketAddr::V4(SocketAddrV4::new(
                Ipv4Addr::UNSPECIFIED,
                9090
            )))
        );
    }

    #[test]
    fn should_override_connect_timeout() {
        let actual = MailboxConfig::default()
            .with_limits(|name| (name == "RELAY_CONNECT_TIMEOUT_MS").then(|| "2500".to_owned()));

        assert_eq!(
            actual,
            Ok(MailboxConfig {
                connect_timeout: Duration::from_millis(2500),
                ..MailboxConfig::default()
            })
        );
    }

    #[test]
    fn should_reject_invalid_bind_address() {
        let actual = bind_address(Some("not-an-address"));

        assert!(
            matches!(actual, Err(ConfigError::InvalidBindAddress { .. })),
            "expected invalid bind address to fail, got {actual:?}"
        );
    }

    #[test]
    fn should_reject_unusable_session_limits_and_liveness_deadlines() {
        for (key, value) in [
            ("RELAY_MAX_SESSIONS_PER_MAILBOX", "0"),
            ("RELAY_MAX_PENDING_PER_MAILBOX", "-1"),
            ("RELAY_PING_INTERVAL_MS", "0"),
            ("RELAY_PROOF_TIMEOUT_MS", "never"),
            ("RELAY_LIVENESS_TIMEOUT_MS", "1"),
            ("RELAY_CONNECT_TIMEOUT_MS", "0"),
            ("RELAY_CONNECT_TIMEOUT_MS", "abc"),
        ] {
            let result = MailboxConfig::default()
                .with_limits(|name| (name == key).then(|| value.to_owned()));
            assert_eq!(result, Err(ConfigError::InvalidLimit(key)));
        }
    }
}
