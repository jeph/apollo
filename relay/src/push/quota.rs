use std::collections::{HashMap, VecDeque};
use std::hash::Hash;
use std::net::IpAddr;
use std::time::{Duration, Instant};

const MINUTE: Duration = Duration::from_secs(60);
const HOUR: Duration = Duration::from_secs(3600);

struct Window<K> {
    hits: VecDeque<(Instant, K)>,
    counts: HashMap<K, usize>,
}

impl<K> Default for Window<K> {
    fn default() -> Self {
        Self {
            hits: VecDeque::new(),
            counts: HashMap::new(),
        }
    }
}

impl<K: Copy + Hash + Eq> Window<K> {
    fn available(&mut self, now: Instant, duration: Duration, key: K, max: usize) -> bool {
        while self
            .hits
            .front()
            .is_some_and(|(at, _)| now.duration_since(*at) >= duration)
        {
            if let Some((_, expired)) = self.hits.pop_front()
                && let Some(count) = self.counts.get_mut(&expired)
            {
                *count -= 1;
                if *count == 0 {
                    self.counts.remove(&expired);
                }
            }
        }
        self.counts.get(&key).copied().unwrap_or_default() < max
    }
    fn record(&mut self, now: Instant, key: K) {
        *self.counts.entry(key).or_default() += 1;
        self.hits.push_back((now, key));
    }
}

type Digest = [u8; 32];

#[derive(Default)]
pub(super) struct Quota {
    total: Window<()>,
    mailbox: Window<Digest>,
    destination: Window<Digest>,
    challenges: Window<()>,
    enrollments: Window<Digest>,
    sources: Window<IpAddr>,
    requests: Window<Digest>,
}

impl Quota {
    pub(super) fn challenge(
        &mut self,
        now: Instant,
        source: IpAddr,
        mailbox: Digest,
        fid: Digest,
    ) -> bool {
        if !self.challenges.available(now, MINUTE, (), 600)
            || !self.sources.available(now, MINUTE, source, 60)
            || !self.requests.available(now, MINUTE, mailbox, 10)
            || !self.enrollments.available(now, HOUR, fid, 3)
        {
            return false;
        }
        self.challenges.record(now, ());
        self.sources.record(now, source);
        self.requests.record(now, mailbox);
        self.enrollments.record(now, fid);
        true
    }

    pub(super) fn notification(&mut self, now: Instant, mailbox: Digest, fid: Digest) -> bool {
        if !self.total.available(now, MINUTE, (), 60_000)
            || !self.mailbox.available(now, MINUTE, mailbox, 120)
            || !self.destination.available(now, MINUTE, fid, 30)
        {
            return false;
        }
        self.total.record(now, ());
        self.mailbox.record(now, mailbox);
        self.destination.record(now, fid);
        true
    }
}

#[cfg(test)]
mod delivery_limits {
    use super::*;

    #[test]
    fn should_share_destination_limits_across_mailboxes_and_recover_on_the_boundary() {
        let mut quota = Quota::default();
        let now = Instant::now();
        for mailbox in 0..30 {
            assert!(quota.notification(now, [mailbox; 32], [1; 32]));
        }
        assert!(!quota.notification(now, [31; 32], [1; 32]));
        assert!(quota.notification(now, [31; 32], [2; 32]));
        assert!(quota.notification(now + MINUTE, [31; 32], [1; 32]));
    }

    #[test]
    fn should_bound_one_mailbox_across_distinct_devices() {
        let mut quota = Quota::default();
        let now = Instant::now();
        for device in 0..120 {
            assert!(quota.notification(now, [1; 32], [device; 32]));
        }
        assert!(!quota.notification(now, [1; 32], [120; 32]));
        assert!(quota.notification(now, [2; 32], [120; 32]));
    }
}
