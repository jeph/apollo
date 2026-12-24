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

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum LogFormat {
    Pretty,
    Json,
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

    #[must_use]
    pub const fn log_format(self) -> LogFormat {
        match self {
            Self::Dev => LogFormat::Pretty,
            Self::Prod => LogFormat::Json,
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
pub struct ServerConfig {
    pub bind_addr: SocketAddr,
    pub profile: BuildProfile,
    pub log_filter: String,
    pub mailbox: MailboxConfig,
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
    InvalidConnectTimeout {
        raw_value: String,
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
            Self::InvalidConnectTimeout { raw_value } => {
                write!(
                    f,
                    "invalid connect timeout '{raw_value}': expected a positive integer number of milliseconds"
                )
            }
        }
    }
}

impl Error for ConfigError {
    fn source(&self) -> Option<&(dyn Error + 'static)> {
        match self {
            Self::InvalidBindAddress { source, .. } => Some(source),
            Self::InvalidConnectTimeout { .. } | Self::InvalidLimit(_) | Self::InvalidPassword => {
                None
            }
        }
    }
}

impl ServerConfig {
    pub fn from_env_values(
        raw_bind_addr: Option<&str>,
        raw_log_filter: Option<&str>,
        raw_connect_timeout_ms: Option<&str>,
        profile: BuildProfile,
    ) -> Result<Self, ConfigError> {
        let log_filter = resolve_log_filter(raw_log_filter, profile);
        let bind_addr = raw_bind_addr
            .map(|value| {
                value
                    .parse()
                    .map_err(|source| ConfigError::InvalidBindAddress {
                        raw_value: value.to_owned(),
                        source,
                    })
            })
            .transpose()?
            .unwrap_or(DEFAULT_BIND_ADDR);

        let mut mailbox = MailboxConfig::default();
        if let Some(connect_timeout) = parse_connect_timeout(raw_connect_timeout_ms)? {
            mailbox.connect_timeout = connect_timeout;
        }

        Ok(Self {
            bind_addr,
            profile,
            log_filter,
            mailbox,
        })
    }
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

fn parse_connect_timeout(raw: Option<&str>) -> Result<Option<Duration>, ConfigError> {
    let raw_timeout = raw.unwrap_or_default();
    let trimmed = raw_timeout.trim();
    if trimmed.is_empty() {
        return Ok(None);
    }

    let invalid = || ConfigError::InvalidConnectTimeout {
        raw_value: raw_timeout.to_owned(),
    };
    let parsed_ms: u64 = trimmed.parse().map_err(|_| invalid())?;
    if parsed_ms == 0 {
        return Err(invalid());
    }

    Ok(Some(Duration::from_millis(parsed_ms)))
}

#[cfg(test)]
mod build_profile {
    use super::BuildProfile;
    use super::DEV_DEFAULT_LOG_FILTER;
    use super::LogFormat;
    use super::PROD_DEFAULT_LOG_FILTER;
    use super::resolve_log_filter;

    #[test]
    fn should_use_verbose_pretty_logging_for_dev_profile() {
        assert_eq!(BuildProfile::Dev.as_str(), "dev");
        assert_eq!(
            BuildProfile::Dev.default_log_filter(),
            DEV_DEFAULT_LOG_FILTER
        );
        assert_eq!(BuildProfile::Dev.log_format(), LogFormat::Pretty);
    }

    #[test]
    fn should_use_info_json_logging_for_prod_profile() {
        assert_eq!(BuildProfile::Prod.as_str(), "prod");
        assert_eq!(
            BuildProfile::Prod.default_log_filter(),
            PROD_DEFAULT_LOG_FILTER
        );
        assert_eq!(BuildProfile::Prod.log_format(), LogFormat::Json);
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
    use std::error::Error;
    use std::net::Ipv4Addr;
    use std::net::SocketAddr;
    use std::net::SocketAddrV4;
    use std::time::Duration;

    use super::BuildProfile;
    use super::ConfigError;
    use super::DEFAULT_BIND_ADDR;
    use super::ServerConfig;
    use crate::mailbox::domain::MailboxConfig;

    #[test]
    fn should_use_default_bind_address_and_profile_logging_when_values_are_absent()
    -> Result<(), Box<dyn Error>> {
        let expected = ServerConfig {
            bind_addr: DEFAULT_BIND_ADDR,
            profile: BuildProfile::Dev,
            log_filter: String::from("apollo_relay=debug,info"),
            mailbox: MailboxConfig::default(),
        };

        let actual = ServerConfig::from_env_values(None, None, None, BuildProfile::Dev)?;

        assert_eq!(actual, expected);
        Ok(())
    }

    #[test]
    fn should_parse_valid_bind_address_log_filter_and_connect_timeout() -> Result<(), Box<dyn Error>>
    {
        let expected = ServerConfig {
            bind_addr: SocketAddr::V4(SocketAddrV4::new(Ipv4Addr::UNSPECIFIED, 9090)),
            profile: BuildProfile::Prod,
            log_filter: String::from("warn"),
            mailbox: MailboxConfig {
                connect_timeout: Duration::from_millis(2500),
                ..MailboxConfig::default()
            },
        };

        let actual = ServerConfig::from_env_values(
            Some("0.0.0.0:9090"),
            Some("warn"),
            Some("2500"),
            BuildProfile::Prod,
        )?;

        assert_eq!(actual, expected);
        Ok(())
    }

    #[test]
    fn should_reject_invalid_bind_address() {
        let actual =
            ServerConfig::from_env_values(Some("not-an-address"), None, None, BuildProfile::Dev);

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
        ] {
            let result = MailboxConfig::default()
                .with_limits(|name| (name == key).then(|| value.to_owned()));
            assert_eq!(result, Err(ConfigError::InvalidLimit(key)));
        }
    }

    #[test]
    fn should_reject_zero_or_non_numeric_connect_timeout() {
        for bad in ["0", "-5", "abc"] {
            let actual = ServerConfig::from_env_values(None, None, Some(bad), BuildProfile::Dev);
            assert_eq!(
                actual,
                Err(ConfigError::InvalidConnectTimeout {
                    raw_value: String::from(bad),
                })
            );
        }
    }
}
