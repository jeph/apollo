use std::time::Duration;

use tokio::sync::Mutex;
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

pub(super) struct DataHeartbeat {
    interval: Duration,
    idle_interval: Duration,
    timeout: Duration,
    activity: Mutex<Activity>,
}

struct Activity {
    received: Instant,
    sent: Instant,
    probe: Probe,
}

pub(super) enum Incoming {
    Data,
    Ping,
    Pong,
}

enum Probe {
    Initial,
    Waiting(Instant),
    Answered,
}

impl DataHeartbeat {
    pub(super) fn new(config: MailboxConfig) -> Self {
        let now = Instant::now();
        Self {
            interval: config.ping_interval,
            idle_interval: config
                .max_data_ping_interval
                .min(config.liveness_timeout / 2)
                .max(config.ping_interval),
            timeout: config.liveness_timeout,
            activity: Mutex::new(Activity {
                received: now,
                sent: now,
                probe: Probe::Initial,
            }),
        }
    }

    pub(super) async fn received(&self, frame: Incoming) {
        let mut activity = self.activity.lock().await;
        let now = Instant::now();
        if now >= activity.received + self.timeout {
            return;
        }
        activity.received = now;
        match frame {
            Incoming::Pong if matches!(activity.probe, Probe::Waiting(_)) => {
                activity.probe = Probe::Answered;
            }
            Incoming::Ping => activity.sent = now,
            Incoming::Pong | Incoming::Data => {}
        }
    }

    pub(super) async fn sent(&self) {
        self.activity.lock().await.sent = Instant::now();
    }

    pub(super) async fn tick(&self) -> Tick {
        loop {
            let wake = {
                let mut activity = self.activity.lock().await;
                let now = Instant::now();
                let deadline = activity.received + self.timeout;
                if now >= deadline {
                    return Tick::Expired;
                }
                let last_exchange = activity.received.min(activity.sent);
                let next_ping = match activity.probe {
                    Probe::Initial => last_exchange + self.interval,
                    Probe::Waiting(last) => last.max(last_exchange) + self.interval,
                    Probe::Answered => last_exchange + self.idle_interval,
                };
                if now >= next_ping {
                    activity.probe = Probe::Waiting(now);
                    activity.sent = now;
                    return Tick::Ping;
                }
                next_ping.min(deadline)
            };
            time::sleep_until(wake).await;
        }
    }
}

#[cfg(test)]
mod data_heartbeat {
    use std::time::Duration;

    use tokio::time::{self, Instant};

    use super::{DataHeartbeat, Heartbeat, Incoming, MailboxConfig, Tick};

    #[tokio::test(start_paused = true)]
    async fn should_reduce_quiet_probes_without_changing_control_cadence() {
        let config = MailboxConfig::default();
        let data = DataHeartbeat::new(config);
        let mut control = Heartbeat::new(config);
        let start = Instant::now();
        let mut data_pings = Vec::new();
        let mut control_pings = Vec::new();
        let end = time::sleep(Duration::from_secs(301));
        tokio::pin!(end);
        loop {
            tokio::select! {
                () = &mut end => break,
                event = data.tick() => {
                    assert_eq!(event, Tick::Ping);
                    data_pings.push(start.elapsed().as_secs());
                    data.received(Incoming::Pong).await;
                }
                event = control.tick() => {
                    assert_eq!(event, Tick::Ping);
                    control_pings.push(start.elapsed().as_secs());
                    control.received();
                }
            }
        }
        assert_eq!(data_pings, [30, 75, 120, 165, 210, 255, 300]);
        assert_eq!(
            control_pings,
            [30, 60, 90, 120, 150, 180, 210, 240, 270, 300]
        );
    }

    #[tokio::test(start_paused = true)]
    async fn should_defer_probes_until_either_direction_is_idle() {
        let data = DataHeartbeat::new(MailboxConfig::default());
        let tick = data.tick();
        tokio::pin!(tick);
        for _ in 0..300 {
            assert!(
                time::timeout(Duration::from_secs(1), &mut tick)
                    .await
                    .is_err()
            );
            data.received(Incoming::Data).await;
            data.sent().await;
        }
        let last_write = Instant::now();
        time::advance(Duration::from_secs(20)).await;
        data.received(Incoming::Data).await;
        assert_eq!(tick.await, Tick::Ping);
        assert_eq!(last_write.elapsed(), Duration::from_secs(30));
    }

    #[tokio::test(start_paused = true)]
    async fn should_retry_and_expire_a_silent_reader_despite_continued_writes() {
        let data = DataHeartbeat::new(MailboxConfig::default());
        assert_eq!(data.tick().await, Tick::Ping);
        time::advance(Duration::from_secs(2)).await;
        data.received(Incoming::Pong).await;
        let last_reply = Instant::now();
        let mut pings = Vec::new();
        loop {
            tokio::select! {
                biased;
                event = data.tick() => match event {
                    Tick::Ping => pings.push(last_reply.elapsed().as_secs()),
                    Tick::Expired => break,
                },
                () = time::sleep(Duration::from_secs(1)) => data.sent().await,
            }
        }
        assert_eq!(pings, [45, 75]);
        assert_eq!(last_reply.elapsed(), Duration::from_secs(90));
    }

    #[tokio::test(start_paused = true)]
    async fn should_keep_peer_pings_local_and_reject_a_late_pong() {
        let data = DataHeartbeat::new(MailboxConfig::default());
        time::advance(Duration::from_secs(25)).await;
        data.received(Incoming::Ping).await;
        let last_ping = Instant::now();
        assert_eq!(data.tick().await, Tick::Ping);
        assert_eq!(last_ping.elapsed(), Duration::from_secs(30));
        time::advance(Duration::from_secs(60)).await;
        data.received(Incoming::Pong).await;
        assert_eq!(data.tick().await, Tick::Expired);
    }

    #[tokio::test(start_paused = true)]
    async fn should_honor_explicit_intervals_and_tight_timeouts()
    -> Result<(), crate::config::ConfigError> {
        for (interval, timeout, first, quiet) in [
            (Some("100"), "101", 100, 100),
            (Some("30000"), "90000", 30_000, 30_000),
            (Some("60000"), "180000", 60_000, 60_000),
            (None, "70000", 30_000, 35_000),
            (None, "40000", 30_000, 30_000),
        ] {
            let config = MailboxConfig::default().with_limits(|key| match key {
                "RELAY_PING_INTERVAL_MS" => interval.map(str::to_owned),
                "RELAY_LIVENESS_TIMEOUT_MS" => Some(timeout.to_owned()),
                _ => None,
            })?;
            let data = DataHeartbeat::new(config);
            let start = Instant::now();
            assert_eq!(data.tick().await, Tick::Ping);
            assert_eq!(start.elapsed(), Duration::from_millis(first));
            data.received(Incoming::Pong).await;
            let reply = Instant::now();
            assert_eq!(data.tick().await, Tick::Ping);
            assert_eq!(reply.elapsed(), Duration::from_millis(quiet));
            while data.tick().await == Tick::Ping {}
            assert_eq!(reply.elapsed(), config.liveness_timeout);
        }
        Ok(())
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
