use std::fmt;
use std::pin::Pin;

const MAX_TOKEN_BYTES: usize = 4096;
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

#[derive(PartialEq, Eq)]
pub struct Push {
    pub(super) token: String,
    pub(super) conversation_id: String,
    pub(super) kind: Kind,
    pub(super) preview: Option<String>,
}

impl fmt::Debug for Push {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("Push")
            .field("kind", &self.kind)
            .finish_non_exhaustive()
    }
}

impl Push {
    #[must_use]
    pub fn new(
        token: String,
        conversation_id: String,
        kind: Kind,
        preview: Option<String>,
    ) -> Option<Self> {
        if token.is_empty()
            || token.len() > MAX_TOKEN_BYTES
            || !token.bytes().all(|b| b.is_ascii_graphic())
            || !valid_destination(&conversation_id, kind)
            || preview.as_deref().is_some_and(|data| !valid_preview(data))
        {
            return None;
        }
        Some(Self {
            token,
            conversation_id,
            kind,
            preview,
        })
    }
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
    use super::{Kind, MAX_PREVIEW_BYTES, MIN_PREVIEW_BYTES, Push};
    use base64::Engine;
    use base64::engine::general_purpose::URL_SAFE_NO_PAD;

    #[test]
    fn should_accept_only_bounded_nonce_and_ciphertext_envelopes() {
        let build = |data| Push::new("token".into(), "thread".into(), Kind::Reply, Some(data));
        for size in [MIN_PREVIEW_BYTES, MAX_PREVIEW_BYTES] {
            assert!(build(URL_SAFE_NO_PAD.encode(vec![255; size])).is_some());
        }
        for size in [MIN_PREVIEW_BYTES - 1, MAX_PREVIEW_BYTES + 1] {
            assert!(build(URL_SAFE_NO_PAD.encode(vec![255; size])).is_none());
        }
        assert!(build("a preview with spaces".into()).is_none());
    }

    #[test]
    fn should_reject_ambiguous_deep_links_and_misrouted_inbox_pushes() {
        let build = |id: &str, kind| Push::new("token".into(), id.into(), kind, None);
        assert!(build("inbox", Kind::Inbox).is_some());
        assert!(build("thread", Kind::Inbox).is_none());
        for id in ["inbox", "INBOX", "", "a..b", "a/b", "?", &"a".repeat(129)] {
            assert!(build(id, Kind::Waiting).is_none());
        }
    }
}
