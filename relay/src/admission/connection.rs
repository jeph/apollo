use std::collections::HashSet;
use std::net::IpAddr;
use std::sync::{Arc, Mutex, Weak};

use axum::http::{HeaderMap, StatusCode};
use tokio::time::Instant;

use super::pool::{Peer, Pool, Rejection, Socket};
use super::{Limits, Role};

pub(crate) struct Admission(Arc<Mutex<Pool>>);

pub(crate) struct Lease {
    pool: Arc<Mutex<Pool>>,
    peer: Peer,
    socket: Mutex<Option<Socket>>,
}

#[derive(Clone)]
pub(crate) struct Connection(Weak<Lease>);

impl Admission {
    pub(crate) fn new(limits: Limits) -> Self {
        Self(Arc::new(Mutex::new(Pool::new(limits))))
    }

    pub(crate) fn replace_proxies(&self, addresses: HashSet<IpAddr>, expires: Instant) {
        let count = addresses.len();
        if let Ok(mut pool) = self.0.lock()
            && pool.replace_proxies(addresses, expires.into_std())
        {
            tracing::info!(
                resolved_addresses = count,
                "trusted proxy addresses updated"
            );
        }
    }

    pub(crate) fn accept(&self, ip: IpAddr) -> Option<Arc<Lease>> {
        let peer = self.0.lock().ok()?.accept(ip, Instant::now().into_std())?;
        Some(Arc::new(Lease {
            pool: Arc::clone(&self.0),
            peer,
            socket: Mutex::default(),
        }))
    }

    pub(crate) fn report(&self, http_timeouts: u64, http_errors: u64) {
        let Ok(mut pool) = self.0.lock() else {
            tracing::error!("connection admission unavailable");
            return;
        };
        let snapshot = pool.snapshot(Instant::now().into_std());
        drop(pool);
        let totals = snapshot.activity;
        tracing::info!(
            http = snapshot.http,
            websockets = snapshot.websockets,
            control = snapshot.controls,
            preauth = snapshot.preauth,
            tracked_ips = snapshot.tracked_ips,
            http_accepted = totals.http_accepted,
            http_rejected = totals.http_rejected,
            http_timeouts,
            http_errors,
            upgrades = totals.upgraded,
            rejected_password = totals.password,
            rejected_proxy_header = totals.invalid_address,
            rejected_plugin_authentication = totals.authentication,
            rejected_capacity = totals.capacity,
            rejected_per_ip = totals.address_limit,
            rejected_preauth = totals.preauth_limit,
            rejected_rate = totals.rate,
            rejected_tracking_capacity = totals.tracking_capacity,
            "connection admission"
        );
    }
}

impl Lease {
    pub(crate) fn connection(self: &Arc<Self>) -> Connection {
        Connection(Arc::downgrade(self))
    }
}

impl Drop for Lease {
    fn drop(&mut self) {
        if let Ok(slot) = self.socket.get_mut()
            && let Ok(mut pool) = self.pool.lock()
        {
            match slot {
                Some(socket) => pool.release_socket(socket),
                None => pool.release_http(self.peer),
            }
        }
    }
}

impl Connection {
    pub(crate) fn admit(&self, headers: &HeaderMap, role: Role) -> Result<IpAddr, StatusCode> {
        let lease = self.0.upgrade().ok_or(StatusCode::SERVICE_UNAVAILABLE)?;
        let mut slot = lease
            .socket
            .lock()
            .map_err(|_| StatusCode::SERVICE_UNAVAILABLE)?;
        if slot.is_some() {
            return Err(StatusCode::BAD_REQUEST);
        }
        let address = match lease.peer {
            Peer::Direct(ip) => Some(ip),
            Peer::Proxy(_) => real_ip(headers),
        };
        let mut pool = lease
            .pool
            .lock()
            .map_err(|_| StatusCode::SERVICE_UNAVAILABLE)?;
        let socket = pool
            .upgrade(lease.peer, address, role, Instant::now().into_std())
            .map_err(|reason| match reason {
                Rejection::InvalidAddress => StatusCode::BAD_REQUEST,
                Rejection::AddressLimit | Rejection::PreauthLimit | Rejection::Rate => {
                    StatusCode::TOO_MANY_REQUESTS
                }
                Rejection::Capacity | Rejection::TrackingCapacity => {
                    StatusCode::SERVICE_UNAVAILABLE
                }
            })?;
        let network = socket.ip;
        *slot = Some(socket);
        Ok(network)
    }

    pub(crate) fn password_rejected(&self) {
        self.with_pool(Pool::password_rejected);
    }

    pub(crate) fn authentication_failed(&self) {
        self.with_pool(Pool::authentication_failed);
    }

    pub(crate) fn established(&self) {
        self.with_socket(Pool::establish);
    }

    pub(crate) fn refund_upgrade(&self) {
        self.with_socket(|pool, socket| pool.refund(socket, Instant::now().into_std()));
    }

    fn with_pool(&self, update: impl FnOnce(&mut Pool)) {
        if let Some(lease) = self.0.upgrade()
            && let Ok(mut pool) = lease.pool.lock()
        {
            update(&mut pool);
        }
    }

    fn with_socket(&self, update: impl FnOnce(&mut Pool, &mut Socket)) {
        if let Some(lease) = self.0.upgrade()
            && let Ok(mut slot) = lease.socket.lock()
            && let Some(socket) = slot.as_mut()
            && let Ok(mut pool) = lease.pool.lock()
        {
            update(&mut pool, socket);
        }
    }
}

fn real_ip(headers: &HeaderMap) -> Option<IpAddr> {
    let addresses = headers.get_all("x-real-ip");
    let mut values = addresses.iter();
    let ip: IpAddr = values.next()?.to_str().ok()?.parse().ok()?;
    let ip = ip.to_canonical();
    (values.next().is_none() && !ip.is_unspecified() && !ip.is_multicast()).then_some(ip)
}

#[cfg(test)]
mod websocket_admission {
    use std::net::{Ipv4Addr, Ipv6Addr};
    use std::time::Duration;

    use axum::http::HeaderValue;
    use tokio::time;

    use super::*;

    const LOCAL: IpAddr = IpAddr::V4(Ipv4Addr::LOCALHOST);
    const OTHER: IpAddr = IpAddr::V4(Ipv4Addr::new(192, 0, 2, 1));

    fn open(admission: &Admission, ip: IpAddr, role: Role) -> Result<Arc<Lease>, StatusCode> {
        let lease = admission
            .accept(ip)
            .ok_or(StatusCode::SERVICE_UNAVAILABLE)?;
        lease.connection().admit(&HeaderMap::new(), role)?;
        Ok(lease)
    }

    #[test]
    fn should_protect_control_capacity_and_release_slots_with_io_despite_retained_handles()
    -> Result<(), StatusCode> {
        let admission = Admission::new(Limits {
            websockets: 3,
            control_reserve: 1,
            ..Limits::default()
        });
        let _app = open(&admission, LOCAL, Role::App)?;
        let data = open(&admission, OTHER, Role::Data)?;
        let handle = data.connection();
        handle.established();
        assert_eq!(
            open(&admission, OTHER, Role::App).err(),
            Some(StatusCode::SERVICE_UNAVAILABLE)
        );
        let _control = open(&admission, LOCAL, Role::Control)?;
        assert_eq!(
            open(&admission, OTHER, Role::Control).err(),
            Some(StatusCode::SERVICE_UNAVAILABLE)
        );

        drop(data);
        let _replacement = open(&admission, OTHER, Role::Data)?;
        assert_eq!(
            handle.admit(&HeaderMap::new(), Role::Data),
            Err(StatusCode::SERVICE_UNAVAILABLE)
        );
        Ok(())
    }

    #[test]
    fn should_reserve_preauth_for_control_and_keep_charging_established_sockets()
    -> Result<(), StatusCode> {
        let admission = Admission::new(Limits {
            per_ip: 3,
            preauth_per_ip: 2,
            ..Limits::default()
        });
        let app = open(&admission, LOCAL, Role::App)?;
        assert_eq!(
            open(&admission, LOCAL, Role::Data).err(),
            Some(StatusCode::TOO_MANY_REQUESTS)
        );
        let control = open(&admission, LOCAL, Role::Control)?;
        app.connection().established();
        let _data = open(&admission, LOCAL, Role::Data)?;
        control.connection().established();
        assert_eq!(
            open(&admission, LOCAL, Role::Control).err(),
            Some(StatusCode::TOO_MANY_REQUESTS)
        );
        Ok(())
    }

    #[test]
    fn should_ignore_spoofed_addresses_and_group_ipv4_mapped_and_ipv6_prefix_peers()
    -> Result<(), StatusCode> {
        let proxy = Ipv6Addr::new(0x2001, 0xdb8, 0, 1, 0, 0, 0, 1);
        let peer = Ipv6Addr::new(0x2001, 0xdb8, 0, 1, 0, 0, 0, 2);
        let sibling = Ipv6Addr::new(0x2001, 0xdb8, 0, 1, 0, 0, 0, 3);
        let other = Ipv6Addr::new(0x2001, 0xdb8, 0, 2, 0, 0, 0, 3);
        let admission = Admission::new(Limits {
            per_ip: 1,
            trusted_proxies: [IpAddr::V6(proxy)].into(),
            ..Limits::default()
        });
        let _local = open(&admission, LOCAL, Role::Control)?;
        let mapped = IpAddr::V6(Ipv4Addr::LOCALHOST.to_ipv6_mapped());
        assert_eq!(
            open(&admission, mapped, Role::Control).err(),
            Some(StatusCode::TOO_MANY_REQUESTS)
        );

        let mut headers = HeaderMap::new();
        headers.insert("x-real-ip", HeaderValue::from_static("203.0.113.1"));
        headers.insert("x-forwarded-for", HeaderValue::from_static("203.0.113.2"));
        let direct = admission
            .accept(peer.into())
            .ok_or(StatusCode::SERVICE_UNAVAILABLE)?;
        direct.connection().admit(&headers, Role::App)?;
        assert_eq!(
            open(&admission, sibling.into(), Role::Data).err(),
            Some(StatusCode::TOO_MANY_REQUESTS)
        );
        let _other = open(&admission, other.into(), Role::Data)?;
        Ok(())
    }

    #[test]
    fn should_require_one_bare_real_ip_from_trusted_proxies_and_share_direct_client_limits()
    -> Result<(), StatusCode> {
        let admission = Admission::new(Limits {
            per_ip: 1,
            trusted_proxies: [LOCAL].into(),
            ..Limits::default()
        });
        let proxy = admission
            .accept(LOCAL)
            .ok_or(StatusCode::SERVICE_UNAVAILABLE)?;
        let connection = proxy.connection();
        let mut headers = HeaderMap::new();
        headers.insert("x-forwarded-for", HeaderValue::from_static("192.0.2.1"));
        assert_eq!(
            connection.admit(&headers, Role::Control),
            Err(StatusCode::BAD_REQUEST)
        );
        headers.insert(
            "x-real-ip",
            HeaderValue::from_static("192.0.2.1, 192.0.2.2"),
        );
        assert_eq!(
            connection.admit(&headers, Role::Control),
            Err(StatusCode::BAD_REQUEST)
        );
        headers.insert("x-real-ip", HeaderValue::from_static("192.0.2.1"));
        headers.append("x-real-ip", HeaderValue::from_static("192.0.2.2"));
        assert_eq!(
            connection.admit(&headers, Role::Control),
            Err(StatusCode::BAD_REQUEST)
        );
        headers.insert("x-real-ip", HeaderValue::from_static("192.0.2.1"));
        connection.admit(&headers, Role::Control)?;
        assert_eq!(
            open(&admission, OTHER, Role::App).err(),
            Some(StatusCode::TOO_MANY_REQUESTS)
        );
        Ok(())
    }

    #[tokio::test(start_paused = true)]
    async fn should_replenish_bursts_without_evicting_rate_limited_or_active_clients()
    -> Result<(), StatusCode> {
        let admission = Admission::new(Limits {
            tracked_ips: 1,
            burst: 2,
            upgrades_per_minute: 30,
            ..Limits::default()
        });
        drop(open(&admission, LOCAL, Role::Control)?);
        drop(open(&admission, LOCAL, Role::Data)?);
        assert_eq!(
            open(&admission, OTHER, Role::Control).err(),
            Some(StatusCode::SERVICE_UNAVAILABLE)
        );
        time::advance(Duration::from_millis(1_999)).await;
        assert_eq!(
            open(&admission, LOCAL, Role::App).err(),
            Some(StatusCode::TOO_MANY_REQUESTS)
        );
        time::advance(Duration::from_millis(1)).await;
        let live = open(&admission, LOCAL, Role::App)?;
        time::advance(Duration::from_secs(6)).await;
        assert_eq!(
            open(&admission, OTHER, Role::Control).err(),
            Some(StatusCode::SERVICE_UNAVAILABLE)
        );
        drop(live);
        time::advance(Duration::from_secs(1)).await;
        let _recovered = open(&admission, OTHER, Role::Control)?;
        Ok(())
    }

    #[tokio::test(start_paused = true)]
    async fn should_return_one_upgrade_per_refunded_socket_to_the_address_budget()
    -> Result<(), StatusCode> {
        let admission = Admission::new(Limits {
            burst: 2,
            upgrades_per_minute: 1,
            ..Limits::default()
        });
        let _control = open(&admission, LOCAL, Role::Control)?;
        let attached = open(&admission, LOCAL, Role::Data)?;
        assert_eq!(
            open(&admission, LOCAL, Role::Data).err(),
            Some(StatusCode::TOO_MANY_REQUESTS)
        );

        attached.connection().refund_upgrade();
        attached.connection().refund_upgrade();

        let _next = open(&admission, LOCAL, Role::Data)?;
        assert_eq!(
            open(&admission, LOCAL, Role::Data).err(),
            Some(StatusCode::TOO_MANY_REQUESTS)
        );
        Ok(())
    }

    #[test]
    fn should_bound_http_before_upgrade_and_free_http_capacity_on_upgrade_or_drop()
    -> Result<(), StatusCode> {
        let admission = Admission::new(Limits {
            http: 2,
            http_per_ip: 1,
            ..Limits::default()
        });
        let local = admission
            .accept(LOCAL)
            .ok_or(StatusCode::SERVICE_UNAVAILABLE)?;
        assert!(admission.accept(LOCAL).is_none());
        let other = admission
            .accept(OTHER)
            .ok_or(StatusCode::SERVICE_UNAVAILABLE)?;
        assert!(admission.accept(Ipv6Addr::LOCALHOST.into()).is_none());
        local.connection().admit(&HeaderMap::new(), Role::App)?;
        let _second = admission
            .accept(LOCAL)
            .ok_or(StatusCode::SERVICE_UNAVAILABLE)?;
        drop(other);
        assert!(admission.accept(OTHER).is_some());
        Ok(())
    }
}
