use std::fmt;
use std::pin::Pin;

const MAX_ID_BYTES: usize = 128;
const MIN_PREVIEW_BYTES: usize = 12 + 16 + 1;
const MAX_PREVIEW_BYTES: usize = 2250;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Kind {
    Reply,
    Waiting,
    Inbox,
    Failure,
    QuestionTimeout,
    ApprovalTimeout,
}

impl Kind {
    #[must_use]
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Reply => "reply",
            Self::Waiting => "waiting",
            Self::Inbox => "inbox",
            Self::Failure => "failure",
            Self::QuestionTimeout => "question_timeout",
            Self::ApprovalTimeout => "approval_timeout",
        }
    }

    #[must_use]
    pub fn parse(value: &str) -> Option<Self> {
        [
            Self::Reply,
            Self::Waiting,
            Self::Inbox,
            Self::Failure,
            Self::QuestionTimeout,
            Self::ApprovalTimeout,
        ]
        .into_iter()
        .find(|kind| kind.as_str() == value)
    }
}

#[derive(Debug, PartialEq, Eq)]
pub enum Push {
    Notification(Notification),
    Challenge(Challenge),
}

#[derive(PartialEq, Eq)]
pub struct Notification {
    pub fid: String,
    pub pairing: String,
    pub conversation_id: String,
    pub kind: Kind,
    pub preview: Option<String>,
}

impl fmt::Debug for Notification {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("Notification")
            .field("kind", &self.kind)
            .finish_non_exhaustive()
    }
}

#[derive(PartialEq, Eq)]
pub struct Challenge {
    pub fid: String,
    pub push_request: String,
    pub challenge: String,
    pub binding: String,
}

impl fmt::Debug for Challenge {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("Challenge").finish_non_exhaustive()
    }
}

#[must_use]
pub fn valid_content(conversation_id: &str, kind: Kind, preview: Option<&str>) -> bool {
    valid_destination(conversation_id, kind) && preview.is_none_or(valid_preview)
}

fn valid_destination(id: &str, kind: Kind) -> bool {
    if kind == Kind::Inbox {
        return id == "inbox";
    }
    id.len() <= MAX_ID_BYTES
        && !id.eq_ignore_ascii_case("inbox")
        && !id.contains("..")
        && id.as_bytes().first().is_some_and(u8::is_ascii_alphanumeric)
        && id
            .bytes()
            .all(|byte| byte.is_ascii_alphanumeric() || matches!(byte, b'_' | b'.' | b'-'))
}

fn valid_preview(data: &str) -> bool {
    use base64::Engine;
    use base64::engine::general_purpose::URL_SAFE_NO_PAD;
    let mut buffer = [0; MAX_PREVIEW_BYTES];
    URL_SAFE_NO_PAD
        .decode_slice(data, &mut buffer)
        .is_ok_and(|length| length >= MIN_PREVIEW_BYTES)
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Delivery {
    Sent,
    DeadToken,
    Failed,
}

pub trait PushSender: Send + Sync {
    fn send(&self, push: Push) -> Pin<Box<dyn Future<Output = Delivery> + Send + '_>>;
}

#[cfg(test)]
mod push_validation {
    use super::{Kind, MAX_PREVIEW_BYTES, MIN_PREVIEW_BYTES, valid_content};
    use base64::Engine;
    use base64::engine::general_purpose::URL_SAFE_NO_PAD;

    #[test]
    fn should_accept_only_bounded_nonce_and_ciphertext_envelopes() {
        let valid = |data: &str| valid_content("thread", Kind::Reply, Some(data));
        for size in [MIN_PREVIEW_BYTES, MAX_PREVIEW_BYTES] {
            assert!(valid(&URL_SAFE_NO_PAD.encode(vec![255; size])));
        }
        for size in [MIN_PREVIEW_BYTES - 1, MAX_PREVIEW_BYTES + 1] {
            assert!(!valid(&URL_SAFE_NO_PAD.encode(vec![255; size])));
        }
        assert!(!valid("a preview with spaces"));
    }

    #[test]
    fn should_reject_ambiguous_deep_links_and_misrouted_inbox_pushes() {
        assert!(valid_content("inbox", Kind::Inbox, None));
        assert!(!valid_content("thread", Kind::Inbox, None));
        for id in ["inbox", "INBOX", "", "a..b", "a/b", "?", &"a".repeat(129)] {
            assert!(!valid_content(id, Kind::Waiting, None));
        }
    }
}
