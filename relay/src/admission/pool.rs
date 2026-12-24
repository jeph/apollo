use std::collections::{HashMap, HashSet};
use std::net::{IpAddr, Ipv6Addr};
use std::time::{Duration, Instant};

use super::Limits;

const MINUTE: Duration = Duration::from_secs(60);

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum Role {
    Control,
    Data,
    App,
}

#[derive(Debug, Clone, Copy)]
pub(super) enum Peer {
    Direct(IpAddr),
    Proxy(IpAddr),
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(super) enum Rejection {
    InvalidAddress,
    Capacity,
    AddressLimit,
    PreauthLimit,
    Rate,
    TrackingCapacity,
}

#[derive(Debug)]
pub(super) struct Socket {
    pub(super) ip: IpAddr,
    role: Role,
    preauth: bool,
    charged: bool,
}

#[derive(Debug, Default)]
struct Counts {
    total: u32,
    non_control: u32,
}

impl Counts {
    fn full(&self, role: Role, limit: u32, reserve: u32) -> bool {
        self.total >= limit || (role != Role::Control && self.non_control >= limit - reserve)
    }

    fn full_for_ip(&self, role: Role, limit: u32) -> bool {
        self.full(role, limit, u32::from(limit > 1))
    }

    fn add(&mut self, role: Role) {
        self.total += 1;
        self.non_control += u32::from(role != Role::Control);
    }

    fn remove(&mut self, role: Role) {
        self.total -= 1;
        self.non_control -= u32::from(role != Role::Control);
    }
}

#[derive(Debug)]
struct Client {
    active: Counts,
    preauth: Counts,
    last_upgrade: Instant,
    debt: Duration,
}

impl Client {
    fn remaining(&self, now: Instant, rate: u32) -> Duration {
        let refill = now.duration_since(self.last_upgrade).saturating_mul(rate);
        self.debt.saturating_sub(refill)
    }

    fn admit(&mut self, role: Role, limits: &Limits, now: Instant) -> Result<(), Rejection> {
        if self.active.full_for_ip(role, limits.per_ip) {
            return Err(Rejection::AddressLimit);
        }
        if self.preauth.full_for_ip(role, limits.preauth_per_ip) {
            return Err(Rejection::PreauthLimit);
        }
        let debt = self.remaining(now, limits.upgrades_per_minute) + MINUTE;
        if debt > MINUTE * limits.burst {
            return Err(Rejection::Rate);
        }
        self.debt = debt;
        self.last_upgrade = now;
        self.active.add(role);
        self.preauth.add(role);
        Ok(())
    }
}

#[derive(Debug, Clone, Copy, Default)]
pub(super) struct Activity {
    pub http_accepted: u64,
    pub http_rejected: u64,
    pub upgraded: u64,
    pub password: u64,
    pub invalid_address: u64,
    pub authentication: u64,
    pub capacity: u64,
    pub address_limit: u64,
    pub preauth_limit: u64,
    pub rate: u64,
    pub tracking_capacity: u64,
}

pub(super) struct Snapshot {
    pub http: u32,
    pub websockets: u32,
    pub controls: u32,
    pub preauth: u32,
    pub tracked_ips: usize,
    pub activity: Activity,
}

pub(super) struct Pool {
    limits: Limits,
    resolved: Option<(HashSet<IpAddr>, Instant)>,
    http: u32,
    http_by_ip: HashMap<IpAddr, u32>,
    active: Counts,
    clients: HashMap<IpAddr, Client>,
    last_sweep: Option<Instant>,
    activity: Activity,
}

fn network(ip: IpAddr) -> IpAddr {
    match ip {
        ip @ IpAddr::V4(_) => ip,
        IpAddr::V6(ip) => IpAddr::V6(Ipv6Addr::from_bits(ip.to_bits() & (u128::MAX << 64))),
    }
}

impl Pool {
    pub(super) fn new(limits: Limits) -> Self {
        Self {
            limits,
            resolved: None,
            http: 0,
            http_by_ip: HashMap::new(),
            active: Counts::default(),
            clients: HashMap::new(),
            last_sweep: None,
            activity: Activity::default(),
        }
    }

    pub(super) fn replace_proxies(&mut self, addresses: HashSet<IpAddr>, expires: Instant) -> bool {
        let changed = self
            .resolved
            .as_ref()
            .is_none_or(|(old, _)| *old != addresses);
        self.resolved = Some((addresses, expires));
        changed
    }

    fn trusts(&self, ip: IpAddr, now: Instant) -> bool {
        self.limits.trusted_proxies.contains(&ip)
            || self
                .resolved
                .as_ref()
                .is_some_and(|(addresses, expires)| now < *expires && addresses.contains(&ip))
    }

    pub(super) fn accept(&mut self, peer: IpAddr, now: Instant) -> Option<Peer> {
        if self.http >= self.limits.http {
            self.activity.http_rejected += 1;
            return None;
        }
        let peer = peer.to_canonical();
        let peer = if self.trusts(peer, now) {
            Peer::Proxy(peer)
        } else {
            let ip = network(peer);
            let count = self.http_by_ip.entry(ip).or_default();
            if *count >= self.limits.http_per_ip {
                self.activity.http_rejected += 1;
                return None;
            }
            *count += 1;
            Peer::Direct(ip)
        };
        self.http += 1;
        self.activity.http_accepted += 1;
        Some(peer)
    }

    pub(super) fn release_http(&mut self, peer: Peer) {
        self.http -= 1;
        if let Peer::Direct(ip) = peer
            && let Some(count) = self.http_by_ip.get_mut(&ip)
        {
            *count -= 1;
            if *count == 0 {
                self.http_by_ip.remove(&ip);
            }
        }
    }

    pub(super) fn upgrade(
        &mut self,
        peer: Peer,
        address: Option<IpAddr>,
        role: Role,
        now: Instant,
    ) -> Result<Socket, Rejection> {
        let result = match peer {
            Peer::Proxy(ip) if !self.trusts(ip, now) => Err(Rejection::InvalidAddress),
            _ => self.admit(address, role, now),
        };
        match result {
            Ok(_) => {
                self.release_http(peer);
                self.activity.upgraded += 1;
            }
            Err(Rejection::InvalidAddress) => self.activity.invalid_address += 1,
            Err(Rejection::Capacity) => self.activity.capacity += 1,
            Err(Rejection::AddressLimit) => self.activity.address_limit += 1,
            Err(Rejection::PreauthLimit) => self.activity.preauth_limit += 1,
            Err(Rejection::Rate) => self.activity.rate += 1,
            Err(Rejection::TrackingCapacity) => self.activity.tracking_capacity += 1,
        }
        result
    }

    fn admit(
        &mut self,
        address: Option<IpAddr>,
        role: Role,
        now: Instant,
    ) -> Result<Socket, Rejection> {
        let ip = network(address.ok_or(Rejection::InvalidAddress)?);
        if self
            .active
            .full(role, self.limits.websockets, self.limits.control_reserve)
        {
            return Err(Rejection::Capacity);
        }
        if self.clients.len() >= self.limits.tracked_ips && !self.clients.contains_key(&ip) {
            self.sweep(now);
            if self.clients.len() >= self.limits.tracked_ips {
                return Err(Rejection::TrackingCapacity);
            }
        }
        let client = self.clients.entry(ip).or_insert_with(|| Client {
            active: Counts::default(),
            preauth: Counts::default(),
            last_upgrade: now,
            debt: Duration::ZERO,
        });
        client.admit(role, &self.limits, now)?;
        self.active.add(role);
        Ok(Socket {
            ip,
            role,
            preauth: true,
            charged: true,
        })
    }

    pub(super) fn password_rejected(&mut self) {
        self.activity.password += 1;
    }

    pub(super) fn authentication_failed(&mut self) {
        self.activity.authentication += 1;
    }

    pub(super) fn establish(&mut self, socket: &mut Socket) {
        if socket.preauth
            && let Some(client) = self.clients.get_mut(&socket.ip)
        {
            client.preauth.remove(socket.role);
            socket.preauth = false;
        }
    }

    pub(super) fn refund(&mut self, socket: &mut Socket, now: Instant) {
        if !socket.charged {
            return;
        }
        socket.charged = false;
        if let Some(client) = self.clients.get_mut(&socket.ip) {
            client.debt = client
                .remaining(now, self.limits.upgrades_per_minute)
                .saturating_sub(MINUTE);
            client.last_upgrade = now;
        }
    }

    pub(super) fn release_socket(&mut self, socket: &mut Socket) {
        self.establish(socket);
        self.active.remove(socket.role);
        if let Some(client) = self.clients.get_mut(&socket.ip) {
            client.active.remove(socket.role);
        }
    }

    fn sweep(&mut self, now: Instant) {
        if self
            .last_sweep
            .is_some_and(|last| now.duration_since(last) < Duration::from_secs(1))
        {
            return;
        }
        self.clients.retain(|_, client| {
            client.active.total > 0
                || !client
                    .remaining(now, self.limits.upgrades_per_minute)
                    .is_zero()
        });
        self.last_sweep = Some(now);
    }

    pub(super) fn snapshot(&mut self, now: Instant) -> Snapshot {
        self.sweep(now);
        Snapshot {
            http: self.http,
            websockets: self.active.total,
            controls: self.active.total - self.active.non_control,
            preauth: self
                .clients
                .values()
                .map(|client| client.preauth.total)
                .sum(),
            tracked_ips: self.clients.len(),
            activity: self.activity,
        }
    }
}
