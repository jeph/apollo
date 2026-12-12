use std::error::Error;
use std::fmt;
use std::net::AddrParseError;
use std::net::Ipv4Addr;
use std::net::SocketAddr;
use std::net::SocketAddrV4;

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
    let Some(value) = raw else {
        return profile.default_log_filter().to_owned();
    };

    let trimmed = value.trim();
    if trimmed.is_empty() {
        return profile.default_log_filter().to_owned();
    }

    trimmed.to_owned()
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ServerConfig {
    pub bind_addr: SocketAddr,
    pub profile: BuildProfile,
    pub log_filter: String,
}

#[derive(Debug, Clone, PartialEq, Eq)]
#[must_use]
pub struct ConfigError {
    raw_value: String,
    source: AddrParseError,
}

impl fmt::Display for ConfigError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(
            f,
            "invalid bind address '{}': {}",
            self.raw_value, self.source
        )
    }
}

impl Error for ConfigError {
    fn source(&self) -> Option<&(dyn Error + 'static)> {
        Some(&self.source)
    }
}

impl ServerConfig {
    pub fn from_env_values(
        raw_bind_addr: Option<&str>,
        raw_log_filter: Option<&str>,
        profile: BuildProfile,
    ) -> Result<Self, ConfigError> {
        let log_filter = resolve_log_filter(raw_log_filter, profile);
        let bind_addr = raw_bind_addr
            .map(|value| {
                value.parse().map_err(|source| ConfigError {
                    raw_value: value.to_owned(),
                    source,
                })
            })
            .transpose()?
            .unwrap_or(DEFAULT_BIND_ADDR);

        Ok(Self {
            bind_addr,
            profile,
            log_filter,
        })
    }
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

    use super::BuildProfile;
    use super::DEFAULT_BIND_ADDR;
    use super::ServerConfig;

    #[test]
    fn should_use_default_bind_address_and_profile_logging_when_values_are_absent()
    -> Result<(), Box<dyn Error>> {
        let expected = ServerConfig {
            bind_addr: DEFAULT_BIND_ADDR,
            profile: BuildProfile::Dev,
            log_filter: String::from("apollo_relay=debug,info"),
        };

        let actual = ServerConfig::from_env_values(None, None, BuildProfile::Dev)?;

        assert_eq!(actual, expected);
        Ok(())
    }

    #[test]
    fn should_parse_valid_bind_address_and_log_override() -> Result<(), Box<dyn Error>> {
        let expected = ServerConfig {
            bind_addr: SocketAddr::V4(SocketAddrV4::new(Ipv4Addr::UNSPECIFIED, 9090)),
            profile: BuildProfile::Prod,
            log_filter: String::from("warn"),
        };

        let actual =
            ServerConfig::from_env_values(Some("0.0.0.0:9090"), Some("warn"), BuildProfile::Prod)?;

        assert_eq!(actual, expected);
        Ok(())
    }

    #[test]
    fn should_reject_invalid_bind_address() {
        let actual = ServerConfig::from_env_values(Some("not-an-address"), None, BuildProfile::Dev);

        assert!(
            actual.is_err(),
            "expected invalid bind address to fail, got {actual:?}"
        );
    }
}
