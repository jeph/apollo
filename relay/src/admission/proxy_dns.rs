use std::collections::HashSet;
use std::io;
use std::net::IpAddr;
use std::time::Duration;

use futures_util::future;
use tokio::net;
use tokio::time::{self, Instant};

use super::Admission;
use super::limits;

const REFRESH_INTERVAL: Duration = Duration::from_secs(5);
const LOOKUP_TIMEOUT: Duration = Duration::from_secs(2);

async fn resolve(name: &str) -> io::Result<Vec<IpAddr>> {
    let addresses = net::lookup_host((name, 0)).await?;
    Ok(addresses.map(|address| address.ip()).collect())
}

fn proxy_ips(answers: Vec<IpAddr>) -> Option<[Option<IpAddr>; 2]> {
    let mut ipv4 = None;
    let mut ipv6 = None;
    for ip in answers {
        let ip = ip.to_canonical();
        let slot = if ip.is_ipv4() { &mut ipv4 } else { &mut ipv6 };
        if !limits::valid_proxy_ip(ip) || slot.is_some_and(|previous| previous != ip) {
            return None;
        }
        *slot = Some(ip);
    }
    (ipv4.is_some() || ipv6.is_some()).then_some([ipv4, ipv6])
}

async fn refresh(
    admission: &Admission,
    names: &[String],
    lookup: impl AsyncFn(&str) -> io::Result<Vec<IpAddr>>,
) {
    let deadline = Instant::now() + LOOKUP_TIMEOUT;
    let queries = names
        .iter()
        .map(|name| time::timeout_at(deadline, lookup(name)));
    let mut addresses = HashSet::new();
    for (name, result) in names.iter().zip(future::join_all(queries).await) {
        match result.ok().and_then(Result::ok).and_then(proxy_ips) {
            Some(ips) => addresses.extend(ips.into_iter().flatten()),
            None => {
                tracing::warn!(
                    host = %name,
                    "trusted proxy lookup failed or ambiguous, ignoring this name"
                );
            }
        }
    }
    admission.replace_proxies(addresses, deadline + REFRESH_INTERVAL + LOOKUP_TIMEOUT);
}

pub(crate) async fn monitor(admission: &Admission, names: &[String]) {
    loop {
        refresh(admission, names, resolve).await;
        time::sleep(REFRESH_INTERVAL).await;
    }
}

#[cfg(test)]
mod proxy_resolution {
    use std::net::{Ipv4Addr, Ipv6Addr};

    use axum::http::{HeaderMap, HeaderValue, StatusCode};

    use super::*;
    use crate::admission::{Limits, Role};

    const CADDY: IpAddr = IpAddr::V4(Ipv4Addr::new(172, 20, 0, 2));
    const REPLACEMENT: IpAddr = IpAddr::V4(Ipv4Addr::new(172, 20, 0, 3));
    const CLIENT: IpAddr = IpAddr::V4(Ipv4Addr::new(192, 0, 2, 1));
    const FIXED: IpAddr = IpAddr::V4(Ipv4Addr::LOCALHOST);

    fn connect(
        admission: &Admission,
        peer: IpAddr,
        header: &'static str,
    ) -> Result<IpAddr, StatusCode> {
        let mut headers = HeaderMap::new();
        headers.insert("x-real-ip", HeaderValue::from_static(header));
        let lease = admission
            .accept(peer)
            .ok_or(StatusCode::SERVICE_UNAVAILABLE)?;
        lease.connection().admit(&headers, Role::App)
    }

    #[tokio::test(start_paused = true)]
    async fn should_isolate_forwarded_clients_and_charge_direct_requests_to_their_peer() {
        let admission = Admission::new(Limits {
            burst: 1,
            ..Limits::default()
        });
        refresh(&admission, &["caddy.".into()], async |_| Ok(vec![CADDY])).await;
        assert_eq!(connect(&admission, CADDY, "192.0.2.1"), Ok(CLIENT));
        assert_eq!(
            connect(&admission, CADDY, "192.0.2.2"),
            Ok(IpAddr::V4(Ipv4Addr::new(192, 0, 2, 2)))
        );
        assert_eq!(
            connect(&admission, CLIENT, "192.0.2.3"),
            Err(StatusCode::TOO_MANY_REQUESTS)
        );
        assert_eq!(
            connect(&admission, CADDY, "192.0.2.1"),
            Err(StatusCode::TOO_MANY_REQUESTS)
        );
    }

    #[tokio::test(start_paused = true)]
    async fn should_revoke_old_addresses_even_during_an_http_handshake() -> Result<(), StatusCode> {
        let admission = Admission::new(Limits::default());
        let names = ["caddy.".into()];
        let v6 = IpAddr::V6(Ipv6Addr::LOCALHOST);
        refresh(&admission, &names, async |_| Ok(vec![CADDY, CADDY, v6])).await;
        assert_eq!(connect(&admission, v6, "192.0.2.1"), Ok(CLIENT));
        let pending = admission
            .accept(CADDY)
            .ok_or(StatusCode::SERVICE_UNAVAILABLE)?;
        refresh(&admission, &names, async |_| Ok(vec![REPLACEMENT])).await;
        let mut headers = HeaderMap::new();
        headers.insert("x-real-ip", HeaderValue::from_static("192.0.2.1"));
        assert_eq!(
            pending.connection().admit(&headers, Role::App),
            Err(StatusCode::BAD_REQUEST)
        );
        assert_eq!(connect(&admission, CADDY, "192.0.2.1"), Ok(CADDY));
        assert_eq!(connect(&admission, REPLACEMENT, "192.0.2.1"), Ok(CLIENT));
        time::advance(REFRESH_INTERVAL + LOOKUP_TIMEOUT * 2).await;
        assert_eq!(
            connect(&admission, REPLACEMENT, "192.0.2.1"),
            Ok(REPLACEMENT)
        );
        Ok(())
    }

    #[tokio::test(start_paused = true)]
    async fn should_drop_failed_or_ambiguous_answers_without_losing_other_proxies() {
        let admission = Admission::new(Limits {
            trusted_proxies: [FIXED].into(),
            ..Limits::default()
        });
        let names = ["caddy.".into(), "edge.".into()];
        for failure in [
            Err(io::Error::from(io::ErrorKind::NotFound)),
            Ok(vec![]),
            Ok(vec![CADDY, REPLACEMENT]),
            Ok(vec![CADDY, IpAddr::V6(Ipv6Addr::UNSPECIFIED)]),
        ] {
            refresh(&admission, &names, async |_| Ok(vec![CADDY])).await;
            assert_eq!(connect(&admission, CADDY, "192.0.2.1"), Ok(CLIENT));
            refresh(&admission, &names, async |name| {
                if name == "edge." {
                    return Ok(vec![REPLACEMENT]);
                }
                failure
                    .as_ref()
                    .cloned()
                    .map_err(|error| io::Error::from(error.kind()))
            })
            .await;
            assert_eq!(connect(&admission, CADDY, "192.0.2.1"), Ok(CADDY));
            assert_eq!(connect(&admission, REPLACEMENT, "192.0.2.1"), Ok(CLIENT));
            assert_eq!(connect(&admission, FIXED, "192.0.2.1"), Ok(CLIENT));
        }
        refresh(&admission, &names, async |_| std::future::pending().await).await;
        assert_eq!(
            connect(&admission, REPLACEMENT, "192.0.2.1"),
            Ok(REPLACEMENT)
        );
        refresh(&admission, &names, async |_| Ok(vec![REPLACEMENT])).await;
        assert_eq!(connect(&admission, REPLACEMENT, "192.0.2.1"), Ok(CLIENT));
    }
}
