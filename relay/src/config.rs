use std::error::Error;
use std::fmt;
use std::net::AddrParseError;
use std::net::Ipv4Addr;
use std::net::SocketAddr;
use std::net::SocketAddrV4;

pub const DEFAULT_BIND_ADDR: SocketAddr =
    SocketAddr::V4(SocketAddrV4::new(Ipv4Addr::LOCALHOST, 8080));

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ServerConfig {
    pub bind_addr: SocketAddr,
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
    pub fn from_bind_addr(raw: Option<&str>) -> Result<Self, ConfigError> {
        let Some(value) = raw else {
            return Ok(Self {
                bind_addr: DEFAULT_BIND_ADDR,
            });
        };

        let bind_addr: SocketAddr = value.parse().map_err(|source| ConfigError {
            raw_value: value.to_owned(),
            source,
        })?;

        Ok(Self { bind_addr })
    }
}

#[cfg(test)]
mod server_config {
    use std::error::Error;
    use std::net::Ipv4Addr;
    use std::net::SocketAddr;
    use std::net::SocketAddrV4;

    use super::DEFAULT_BIND_ADDR;
    use super::ServerConfig;

    #[test]
    fn should_use_default_bind_address_when_value_is_absent() -> Result<(), Box<dyn Error>> {
        let expected = ServerConfig {
            bind_addr: DEFAULT_BIND_ADDR,
        };

        let actual = ServerConfig::from_bind_addr(None)?;

        assert_eq!(actual, expected);
        Ok(())
    }

    #[test]
    fn should_parse_valid_bind_address() -> Result<(), Box<dyn Error>> {
        let expected = ServerConfig {
            bind_addr: SocketAddr::V4(SocketAddrV4::new(Ipv4Addr::UNSPECIFIED, 9090)),
        };

        let actual = ServerConfig::from_bind_addr(Some("0.0.0.0:9090"))?;

        assert_eq!(actual, expected);
        Ok(())
    }

    #[test]
    fn should_reject_invalid_bind_address() {
        let actual = ServerConfig::from_bind_addr(Some("not-an-address"));

        assert!(
            actual.is_err(),
            "expected invalid bind address to fail parsing"
        );
    }
}
