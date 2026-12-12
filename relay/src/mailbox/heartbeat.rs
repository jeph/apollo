use std::time::Duration;

use tokio::time::{self, Instant};

use super::domain::MailboxConfig;

pub(super) struct Heartbeat {
    interval: Duration,
    timeout: Duration,
    next_ping: Instant,
    deadline: Instant,
}

#[derive(Debug, PartialEq, Eq)]
pub(super) enum Tick {
    Ping,
    Expired,
}

impl Heartbeat {
    pub(super) fn new(config: MailboxConfig) -> Self {
        let now = Instant::now();
        Self {
            interval: config.ping_interval,
            timeout: config.liveness_timeout,
            next_ping: now + config.ping_interval,
            deadline: now + config.liveness_timeout,
        }
    }

    pub(super) fn received(&mut self) {
        self.deadline = Instant::now() + self.timeout;
    }

    pub(super) async fn tick(&mut self) -> Tick {
        time::sleep_until(self.next_ping.min(self.deadline)).await;
        let now = Instant::now();
        if now >= self.deadline {
            return Tick::Expired;
        }
        self.next_ping = now + self.interval;
        Tick::Ping
    }
}

#[cfg(test)]
mod peer_liveness {
    use super::{Heartbeat, MailboxConfig, Tick};
    use tokio::time::{self, Instant};

    #[tokio::test(start_paused = true)]
    async fn should_keep_quiet_responsive_peers_and_expire_only_after_the_last_reply() {
        let config = MailboxConfig::default();
        let mut heartbeat = Heartbeat::new(config);
        for _ in 0..5 {
            assert_eq!(heartbeat.tick().await, Tick::Ping);
            heartbeat.received();
        }
        time::advance(config.ping_interval / 2).await;
        heartbeat.received();
        let last_reply = Instant::now();
        let cutoff = config.liveness_timeout + config.ping_interval;
        let expiry = async { while heartbeat.tick().await == Tick::Ping {} };
        assert!(time::timeout(cutoff, expiry).await.is_ok());
        assert_eq!(last_reply.elapsed(), config.liveness_timeout);
    }
}
