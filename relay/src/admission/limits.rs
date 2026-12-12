use std::collections::HashSet;
use std::net::IpAddr;
use std::time::Duration;

use crate::config::{self, ConfigError};

const DEFAULT_WEBSOCKETS: u32 = 2_000;
const RESERVE: &str = "RELAY_CONTROL_RESERVE";
const TRACKED: &str = "RELAY_MAX_TRACKED_IPS";
const TIMEOUT: &str = "RELAY_HTTP_TIMEOUT_MS";
const TRUSTED_PROXIES: &str = "RELAY_TRUSTED_PROXIES";

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Limits {
    pub(super) websockets: u32,
    pub(super) control_reserve: u32,
    pub(super) per_ip: u32,
    pub(super) preauth_per_ip: u32,
    pub(super) upgrades_per_minute: u32,
    pub(super) burst: u32,
    pub(super) tracked_ips: usize,
    pub(super) http: u32,
    pub(super) http_per_ip: u32,
    pub(crate) http_timeout: Duration,
    pub(super) trusted_proxies: HashSet<IpAddr>,
}

fn default_reserve(websockets: u32) -> u32 {
    websockets.div_ceil(20)
}

impl Default for Limits {
    fn default() -> Self {
        Self {
            websockets: DEFAULT_WEBSOCKETS,
            control_reserve: default_reserve(DEFAULT_WEBSOCKETS),
            per_ip: 64,
            preauth_per_ip: 8,
            upgrades_per_minute: 30,
            burst: 16,
            tracked_ips: 65_536,
            http: 256,
            http_per_ip: 16,
            http_timeout: Duration::from_secs(5),
            trusted_proxies: HashSet::new(),
        }
    }
}

impl Limits {
    pub fn from_env(get: impl Fn(&str) -> Option<String>) -> Result<Self, ConfigError> {
        let mut limits = Self::default();
        for (key, value) in [
            ("RELAY_MAX_WEBSOCKETS", &mut limits.websockets),
            ("RELAY_MAX_WEBSOCKETS_PER_IP", &mut limits.per_ip),
            ("RELAY_MAX_PREAUTH_PER_IP", &mut limits.preauth_per_ip),
            ("RELAY_UPGRADES_PER_MINUTE", &mut limits.upgrades_per_minute),
            ("RELAY_UPGRADE_BURST", &mut limits.burst),
            ("RELAY_MAX_HTTP_CONNECTIONS", &mut limits.http),
            ("RELAY_MAX_HTTP_PER_IP", &mut limits.http_per_ip),
        ] {
            if let Some(raw) = get(key) {
                *value = config::positive(key, &raw)?;
            }
        }
        limits.control_reserve = match get(RESERVE) {
            Some(raw) => config::positive(RESERVE, &raw)?,
            None => default_reserve(limits.websockets),
        };
        if limits.control_reserve >= limits.websockets {
            return Err(ConfigError::InvalidLimit(RESERVE));
        }
        if let Some(raw) = get(TRACKED) {
            limits.tracked_ips = config::positive(TRACKED, &raw)?;
        }
        if let Some(raw) = get(TIMEOUT) {
            let millis: u32 = config::positive(TIMEOUT, &raw)?;
            limits.http_timeout = Duration::from_millis(millis.into());
        }
        if let Some(raw) = get(TRUSTED_PROXIES) {
            for address in raw.split(',') {
                let ip: IpAddr = address
                    .trim()
                    .parse()
                    .map_err(|_| ConfigError::InvalidLimit(TRUSTED_PROXIES))?;
                let ip = ip.to_canonical();
                if ip.is_unspecified() || ip.is_multicast() {
                    return Err(ConfigError::InvalidLimit(TRUSTED_PROXIES));
                }
                limits.trusted_proxies.insert(ip);
            }
        }
        Ok(limits)
    }
}

#[cfg(test)]
mod admission_config {
    use super::*;

    #[test]
    fn should_reject_limits_that_disable_protection_or_leave_no_room_for_data() {
        for (key, value) in [
            ("RELAY_MAX_HTTP_CONNECTIONS", "0"),
            ("RELAY_HTTP_TIMEOUT_MS", "-1"),
            ("RELAY_UPGRADE_BURST", ""),
            ("RELAY_MAX_TRACKED_IPS", "0"),
            (RESERVE, "3"),
            (TRUSTED_PROXIES, "127.0.0.1,10.0.0.0/8"),
            (TRUSTED_PROXIES, "::"),
            (TRUSTED_PROXIES, "127.0.0.1,"),
        ] {
            let actual = Limits::from_env(|name| match name {
                "RELAY_MAX_WEBSOCKETS" => Some("3".to_owned()),
                name if name == key => Some(value.to_owned()),
                _ => None,
            });
            assert_eq!(actual, Err(ConfigError::InvalidLimit(key)));
        }
    }
}
