use std::collections::HashMap;
use std::error::Error;
use std::fmt;
use std::sync::Arc;
use std::time::Duration;

use tokio::sync::mpsc;
use tokio::sync::mpsc::error::TrySendError;
use tokio::sync::oneshot;
use tokio::sync::{Mutex, Semaphore};

pub const MAX_IDENTIFIER_LEN: usize = 128;
pub const MAX_APP_HANDSHAKE_BYTES: usize = 1024;
pub const MAX_CONTROL_MESSAGE_BYTES: usize = 64 * 1024;
pub const MAX_DATA_MESSAGE_BYTES: usize = 65_535;

const CONTROL_CHANNEL_CAPACITY: usize = 64;
pub(super) const MAX_PUSHES_PER_MAILBOX: usize = 8;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct MailboxConfig {
    pub connect_timeout: Duration,
    pub proof_timeout: Duration,
    pub ping_interval: Duration,
    pub max_data_ping_interval: Duration,
    pub liveness_timeout: Duration,
    pub max_sessions_per_mailbox: usize,
    pub max_pending_sessions_per_mailbox: usize,
}

impl Default for MailboxConfig {
    fn default() -> Self {
        Self {
            connect_timeout: Duration::from_secs(10),
            proof_timeout: Duration::from_secs(5),
            ping_interval: Duration::from_secs(30),
            max_data_ping_interval: Duration::from_secs(45),
            liveness_timeout: Duration::from_secs(90),
            max_sessions_per_mailbox: 16,
            max_pending_sessions_per_mailbox: 8,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum IdentifierKind {
    MailboxId,
    SessionId,
    DeviceId,
    PairingChallengeId,
}

impl IdentifierKind {
    #[must_use]
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::MailboxId => "mailbox_id",
            Self::SessionId => "session_id",
            Self::DeviceId => "device_id",
            Self::PairingChallengeId => "challenge_id",
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
#[must_use]
pub enum IdentifierError {
    Empty(IdentifierKind),
    TooLong(IdentifierKind),
    InvalidCharacters(IdentifierKind),
}

impl fmt::Display for IdentifierError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Empty(kind) => write!(f, "{} must not be empty", kind.as_str()),
            Self::TooLong(kind) => write!(
                f,
                "{} exceeds maximum length of {MAX_IDENTIFIER_LEN}",
                kind.as_str()
            ),
            Self::InvalidCharacters(kind) => write!(
                f,
                "{} must contain only ASCII letters, digits, '-' or '_'",
                kind.as_str()
            ),
        }
    }
}

impl Error for IdentifierError {}

fn validate_identifier(raw: String, kind: IdentifierKind) -> Result<String, IdentifierError> {
    if raw.is_empty() {
        return Err(IdentifierError::Empty(kind));
    }
    if raw.len() > MAX_IDENTIFIER_LEN {
        return Err(IdentifierError::TooLong(kind));
    }
    if !raw
        .bytes()
        .all(|byte| byte.is_ascii_alphanumeric() || byte == b'-' || byte == b'_')
    {
        return Err(IdentifierError::InvalidCharacters(kind));
    }
    Ok(raw)
}

#[derive(Debug, Clone, PartialEq, Eq, Hash)]
pub struct MailboxId(String);

impl MailboxId {
    pub fn new(raw: impl Into<String>) -> Result<Self, IdentifierError> {
        validate_identifier(raw.into(), IdentifierKind::MailboxId).map(Self)
    }

    #[must_use]
    pub fn as_str(&self) -> &str {
        &self.0
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Hash)]
pub struct SessionId(String);

impl SessionId {
    pub fn new(raw: impl Into<String>) -> Result<Self, IdentifierError> {
        validate_identifier(raw.into(), IdentifierKind::SessionId).map(Self)
    }

    #[must_use]
    pub fn from_entropy_bytes(bytes: &[u8; 16]) -> Self {
        Self(format!("{:032x}", u128::from_be_bytes(*bytes)))
    }

    #[must_use]
    pub fn as_str(&self) -> &str {
        &self.0
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Hash)]
pub struct DeviceId(String);

impl DeviceId {
    pub fn new(raw: impl Into<String>) -> Result<Self, IdentifierError> {
        validate_identifier(raw.into(), IdentifierKind::DeviceId).map(Self)
    }

    #[must_use]
    pub fn as_str(&self) -> &str {
        &self.0
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Hash)]
pub struct PairingChallengeId(String);

impl PairingChallengeId {
    pub fn new(raw: impl Into<String>) -> Result<Self, IdentifierError> {
        validate_identifier(raw.into(), IdentifierKind::PairingChallengeId).map(Self)
    }

    #[must_use]
    pub fn as_str(&self) -> &str {
        &self.0
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum AppIdentity {
    Device(DeviceId),
    PairingChallenge(PairingChallengeId),
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub struct RegistrationId(u64);

impl RegistrationId {
    #[must_use]
    pub const fn as_u64(self) -> u64 {
        self.0
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum PluginControlCommand {
    AppConnect {
        session_id: SessionId,
        mailbox_id: MailboxId,
        identity: AppIdentity,
    },
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SessionRejection {
    Unauthorized,
    Busy,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[must_use]
pub enum AppSessionError {
    PluginOffline,
    TooManyPendingSessions,
}

pub trait SessionIdGenerator: Send + Sync {
    fn generate(&self) -> SessionId;
}

#[derive(Debug)]
pub struct PluginRegistration {
    pub registration_id: RegistrationId,
    pub commands: mpsc::Receiver<PluginControlCommand>,
    pub replaced: oneshot::Receiver<()>,
    pub(super) push_slots: Arc<Semaphore>,
}

#[derive(Debug)]
pub struct PendingAppSession<P> {
    pub session_id: SessionId,
    pub peer_rx: oneshot::Receiver<Result<P, SessionRejection>>,
}

type PeerSender<P> = oneshot::Sender<Result<P, SessionRejection>>;

struct RegisteredPlugin<P> {
    registration_id: RegistrationId,
    command_tx: mpsc::Sender<PluginControlCommand>,
    replaced_tx: oneshot::Sender<()>,
    push_slots: Arc<Semaphore>,
    pending: HashMap<SessionId, PeerSender<P>>,
}

struct RegistryState<P> {
    next_registration_id: u64,
    plugins: HashMap<MailboxId, RegisteredPlugin<P>>,
}

impl<P> RegistryState<P> {
    fn take_pending(
        &mut self,
        mailbox_id: &MailboxId,
        session_id: &SessionId,
    ) -> Option<PeerSender<P>> {
        self.plugins.get_mut(mailbox_id)?.pending.remove(session_id)
    }
}

#[derive(Debug, Default)]
struct SessionCounts(std::sync::Mutex<HashMap<MailboxId, usize>>);

pub(super) struct SessionSlot<'a> {
    counts: &'a SessionCounts,
    mailbox: &'a MailboxId,
}

impl Drop for SessionSlot<'_> {
    fn drop(&mut self) {
        let Ok(mut counts) = self.counts.0.lock() else {
            return;
        };
        if let Some(count) = counts.get_mut(self.mailbox) {
            *count -= 1;
            if *count == 0 {
                counts.remove(self.mailbox);
            }
        }
    }
}

pub struct MailboxRegistry<P> {
    config: MailboxConfig,
    id_generator: Arc<dyn SessionIdGenerator>,
    state: Mutex<RegistryState<P>>,
    sessions: SessionCounts,
}

impl<P> fmt::Debug for MailboxRegistry<P> {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("MailboxRegistry")
            .field("config", &self.config)
            .finish_non_exhaustive()
    }
}

impl<P> MailboxRegistry<P> {
    #[must_use]
    pub fn new(config: MailboxConfig, id_generator: Arc<dyn SessionIdGenerator>) -> Self {
        Self {
            config,
            id_generator,
            state: Mutex::new(RegistryState {
                next_registration_id: 1,
                plugins: HashMap::new(),
            }),
            sessions: SessionCounts::default(),
        }
    }

    #[must_use]
    pub const fn config(&self) -> MailboxConfig {
        self.config
    }

    pub(super) fn reserve_session<'a>(&'a self, mailbox: &'a MailboxId) -> Option<SessionSlot<'a>> {
        let mut counts = self.sessions.0.lock().ok()?;
        let count = counts.entry(mailbox.clone()).or_default();
        if *count >= self.config.max_sessions_per_mailbox {
            return None;
        }
        *count += 1;
        Some(SessionSlot {
            counts: &self.sessions,
            mailbox,
        })
    }

    pub(super) fn counts(&self) -> Option<(usize, usize, usize)> {
        let state = self.state.try_lock().ok()?;
        let sessions = self.sessions.0.try_lock().ok()?.values().sum();
        let pending = state
            .plugins
            .values()
            .map(|plugin| plugin.pending.len())
            .sum();
        Some((state.plugins.len(), pending, sessions))
    }

    pub async fn register_plugin(&self, mailbox_id: MailboxId) -> PluginRegistration {
        let (command_tx, commands) = mpsc::channel(CONTROL_CHANNEL_CAPACITY);
        let (replaced_tx, replaced) = oneshot::channel();

        let (registration_id, push_slots) = {
            let mut state = self.state.lock().await;
            let registration_id = RegistrationId(state.next_registration_id);
            state.next_registration_id = state.next_registration_id.wrapping_add(1);

            let push_slots = state.plugins.get(&mailbox_id).map_or_else(
                || Arc::new(Semaphore::new(MAX_PUSHES_PER_MAILBOX)),
                |existing| Arc::clone(&existing.push_slots),
            );
            let previous = state.plugins.insert(
                mailbox_id,
                RegisteredPlugin {
                    registration_id,
                    command_tx,
                    replaced_tx,
                    push_slots: Arc::clone(&push_slots),
                    pending: HashMap::new(),
                },
            );

            if let Some(old_plugin) = previous {
                let _ = old_plugin.replaced_tx.send(());
            }

            (registration_id, push_slots)
        };

        PluginRegistration {
            registration_id,
            commands,
            replaced,
            push_slots,
        }
    }

    pub async fn unregister_plugin(&self, mailbox_id: &MailboxId, registration_id: RegistrationId) {
        let mut state = self.state.lock().await;
        let is_current = state
            .plugins
            .get(mailbox_id)
            .is_some_and(|plugin| plugin.registration_id == registration_id);

        if is_current {
            state.plugins.remove(mailbox_id);
        }
    }

    pub async fn request_app_session(
        &self,
        mailbox_id: &MailboxId,
        identity: AppIdentity,
    ) -> Result<PendingAppSession<P>, AppSessionError> {
        let mut state = self.state.lock().await;

        let Some(plugin) = state.plugins.get_mut(mailbox_id) else {
            return Err(AppSessionError::PluginOffline);
        };

        if plugin.pending.len() >= self.config.max_pending_sessions_per_mailbox {
            return Err(AppSessionError::TooManyPendingSessions);
        }

        let session_id = self.id_generator.generate();

        let command = PluginControlCommand::AppConnect {
            session_id: session_id.clone(),
            mailbox_id: mailbox_id.clone(),
            identity,
        };

        match plugin.command_tx.try_send(command) {
            Ok(()) => {}
            Err(TrySendError::Closed(_)) => return Err(AppSessionError::PluginOffline),
            Err(TrySendError::Full(_)) => return Err(AppSessionError::TooManyPendingSessions),
        }

        let (peer_tx, peer_rx) = oneshot::channel();
        plugin.pending.insert(session_id.clone(), peer_tx);

        Ok(PendingAppSession {
            session_id,
            peer_rx,
        })
    }

    pub async fn cancel_pending_session(
        &self,
        mailbox_id: &MailboxId,
        session_id: &SessionId,
    ) -> bool {
        let mut state = self.state.lock().await;
        state.take_pending(mailbox_id, session_id).is_some()
    }

    pub async fn reject_pending_session(
        &self,
        mailbox_id: &MailboxId,
        session_id: &SessionId,
        rejection: SessionRejection,
    ) -> bool {
        let pending = self.state.lock().await.take_pending(mailbox_id, session_id);
        let Some(peer_tx) = pending else {
            return false;
        };
        let _ = peer_tx.send(Err(rejection));
        true
    }

    pub async fn attach_plugin_data(
        &self,
        mailbox_id: &MailboxId,
        session_id: &SessionId,
        peer: P,
    ) -> Result<(), P> {
        let pending = self.state.lock().await.take_pending(mailbox_id, session_id);

        let Some(peer_tx) = pending else {
            return Err(peer);
        };

        if let Err(Ok(returned_peer)) = peer_tx.send(Ok(peer)) {
            return Err(returned_peer);
        }
        Ok(())
    }
}

#[cfg(test)]
mod identifiers {
    use super::DeviceId;
    use super::IdentifierError;
    use super::IdentifierKind;
    use super::MAX_IDENTIFIER_LEN;
    use super::MailboxId;
    use super::PairingChallengeId;
    use super::SessionId;

    #[test]
    fn should_accept_valid_url_safe_identifiers() {
        let mailbox = MailboxId::new("AbZ_09-mailbox");
        let session = SessionId::new("sess_01-AZ");
        let device = DeviceId::new("dev-42_iphone");
        let challenge = PairingChallengeId::new("q83vEjRWeJCrze8SNFZ4kA");

        assert_eq!(
            mailbox.as_ref().map(MailboxId::as_str),
            Ok("AbZ_09-mailbox")
        );
        assert_eq!(session.as_ref().map(SessionId::as_str), Ok("sess_01-AZ"));
        assert_eq!(device.as_ref().map(DeviceId::as_str), Ok("dev-42_iphone"));
        assert_eq!(
            challenge.as_ref().map(PairingChallengeId::as_str),
            Ok("q83vEjRWeJCrze8SNFZ4kA")
        );
    }

    #[test]
    fn should_accept_identifier_at_exact_maximum_length() {
        let max_len_value = "a".repeat(MAX_IDENTIFIER_LEN);

        let actual = MailboxId::new(max_len_value.clone());

        assert_eq!(
            actual.as_ref().map(MailboxId::as_str),
            Ok(max_len_value.as_str())
        );
    }

    #[test]
    fn should_reject_empty_identifiers() {
        assert_eq!(
            MailboxId::new(""),
            Err(IdentifierError::Empty(IdentifierKind::MailboxId))
        );
        assert_eq!(
            SessionId::new(""),
            Err(IdentifierError::Empty(IdentifierKind::SessionId))
        );
        assert_eq!(
            DeviceId::new(""),
            Err(IdentifierError::Empty(IdentifierKind::DeviceId))
        );
    }

    #[test]
    fn should_reject_identifiers_exceeding_maximum_length() {
        let too_long = "x".repeat(MAX_IDENTIFIER_LEN + 1);

        let actual = SessionId::new(too_long);

        assert_eq!(
            actual,
            Err(IdentifierError::TooLong(IdentifierKind::SessionId))
        );
    }

    #[test]
    fn should_reject_identifiers_with_disallowed_or_unicode_characters() {
        for invalid in ["has space", "a/b", "a.b", "héllo", "emoji😀", "line\nbreak"] {
            assert_eq!(
                DeviceId::new(invalid),
                Err(IdentifierError::InvalidCharacters(IdentifierKind::DeviceId)),
                "expected '{invalid}' to be rejected"
            );
        }
    }

    #[test]
    fn should_encode_entropy_bytes_as_lowercase_hex_session_id() {
        let bytes: [u8; 16] = [
            0x00, 0x0f, 0x10, 0xab, 0xcd, 0xef, 0x12, 0x34, 0x56, 0x78, 0x9a, 0xbc, 0xde, 0xf0,
            0x01, 0xff,
        ];

        let actual = SessionId::from_entropy_bytes(&bytes);

        assert_eq!(actual.as_str(), "000f10abcdef123456789abcdef001ff");
    }
}

#[cfg(test)]
mod mailbox_registry {
    use std::error::Error;
    use std::sync::Arc;
    use std::sync::atomic::AtomicU64;
    use std::sync::atomic::Ordering;

    use super::AppIdentity;
    use super::AppSessionError;
    use super::DeviceId;
    use super::IdentifierError;
    use super::MailboxConfig;
    use super::MailboxId;
    use super::MailboxRegistry;
    use super::PairingChallengeId;
    use super::PluginControlCommand;
    use super::SessionId;
    use super::SessionIdGenerator;
    use super::SessionRejection;

    #[derive(Debug, Clone, Copy, PartialEq, Eq)]
    struct FakePeer(u32);

    struct SequentialSessionIdGenerator {
        next: AtomicU64,
    }

    impl SequentialSessionIdGenerator {
        fn new() -> Self {
            Self {
                next: AtomicU64::new(1),
            }
        }
    }

    impl SessionIdGenerator for SequentialSessionIdGenerator {
        fn generate(&self) -> SessionId {
            let value = self.next.fetch_add(1, Ordering::Relaxed);
            SessionId::from_entropy_bytes(&u128::from(value).to_be_bytes())
        }
    }

    fn new_registry(config: MailboxConfig) -> MailboxRegistry<FakePeer> {
        MailboxRegistry::new(config, Arc::new(SequentialSessionIdGenerator::new()))
    }

    fn expected_session_id(n: u64) -> SessionId {
        SessionId::from_entropy_bytes(&u128::from(n).to_be_bytes())
    }

    fn phone() -> Result<AppIdentity, IdentifierError> {
        DeviceId::new("phone-1").map(AppIdentity::Device)
    }

    #[tokio::test]
    async fn should_reject_app_session_when_no_plugin_is_registered() -> Result<(), Box<dyn Error>>
    {
        let registry = new_registry(MailboxConfig::default());
        let mailbox = MailboxId::new("mailbox-offline")?;

        let actual = registry.request_app_session(&mailbox, phone()?).await;

        assert_eq!(actual.err(), Some(AppSessionError::PluginOffline));
        Ok(())
    }

    #[tokio::test]
    async fn should_signal_plugin_and_deliver_peer_on_session_attach() -> Result<(), Box<dyn Error>>
    {
        let registry = new_registry(MailboxConfig::default());
        let mailbox = MailboxId::new("mailbox-alpha")?;
        let challenge = AppIdentity::PairingChallenge(PairingChallengeId::new("code-1")?);
        let mut registration = registry.register_plugin(mailbox.clone()).await;

        let pending = registry
            .request_app_session(&mailbox, challenge.clone())
            .await
            .map_err(|err| format!("unexpected error: {err:?}"))?;

        let received_command = registration.commands.recv().await;
        assert_eq!(
            received_command,
            Some(PluginControlCommand::AppConnect {
                session_id: expected_session_id(1),
                mailbox_id: mailbox.clone(),
                identity: challenge,
            })
        );

        let attach_result = registry
            .attach_plugin_data(&mailbox, &pending.session_id, FakePeer(77))
            .await;
        assert_eq!(attach_result, Ok(()));

        let delivered = pending.peer_rx.await?;
        assert_eq!(delivered, Ok(FakePeer(77)));
        Ok(())
    }

    #[tokio::test]
    async fn should_replace_existing_plugin_and_preserve_new_registration_on_old_unregister()
    -> Result<(), Box<dyn Error>> {
        let registry = new_registry(MailboxConfig::default());
        let mailbox = MailboxId::new("mailbox-replace")?;

        let first = registry.register_plugin(mailbox.clone()).await;
        let pending_before_replace = registry
            .request_app_session(&mailbox, phone()?)
            .await
            .map_err(|err| format!("unexpected error: {err:?}"))?;

        let mut second = registry.register_plugin(mailbox.clone()).await;

        assert_eq!(first.replaced.await, Ok(()));
        assert!(pending_before_replace.peer_rx.await.is_err());

        registry
            .unregister_plugin(&mailbox, first.registration_id)
            .await;

        let pending_after_replace = registry
            .request_app_session(&mailbox, phone()?)
            .await
            .map_err(|err| format!("unexpected error: {err:?}"))?;
        assert_eq!(
            second.commands.recv().await,
            Some(PluginControlCommand::AppConnect {
                session_id: expected_session_id(2),
                mailbox_id: mailbox,
                identity: phone()?,
            })
        );
        drop(pending_after_replace);
        Ok(())
    }

    #[tokio::test]
    async fn should_fail_pending_sessions_when_plugin_unregisters() -> Result<(), Box<dyn Error>> {
        let registry = new_registry(MailboxConfig::default());
        let mailbox = MailboxId::new("mailbox-drop")?;
        let registration = registry.register_plugin(mailbox.clone()).await;

        let pending = registry
            .request_app_session(&mailbox, phone()?)
            .await
            .map_err(|err| format!("unexpected error: {err:?}"))?;

        registry
            .unregister_plugin(&mailbox, registration.registration_id)
            .await;

        assert!(pending.peer_rx.await.is_err());
        assert_eq!(
            registry.request_app_session(&mailbox, phone()?).await.err(),
            Some(AppSessionError::PluginOffline)
        );
        Ok(())
    }

    #[tokio::test]
    async fn should_reject_attaching_to_unknown_mismatched_or_already_claimed_session()
    -> Result<(), Box<dyn Error>> {
        let registry = new_registry(MailboxConfig::default());
        let mailbox_a = MailboxId::new("mailbox-a")?;
        let mailbox_b = MailboxId::new("mailbox-b")?;
        let _registration = registry.register_plugin(mailbox_a.clone()).await;

        let pending = registry
            .request_app_session(&mailbox_a, phone()?)
            .await
            .map_err(|err| format!("unexpected error: {err:?}"))?;

        let wrong_mailbox = registry
            .attach_plugin_data(&mailbox_b, &pending.session_id, FakePeer(1))
            .await;
        assert_eq!(wrong_mailbox, Err(FakePeer(1)));

        let first_claim = registry
            .attach_plugin_data(&mailbox_a, &pending.session_id, FakePeer(2))
            .await;
        assert_eq!(first_claim, Ok(()));

        let second_claim = registry
            .attach_plugin_data(&mailbox_a, &pending.session_id, FakePeer(3))
            .await;
        assert_eq!(second_claim, Err(FakePeer(3)));

        let unknown_session = registry
            .attach_plugin_data(&mailbox_a, &SessionId::new("nonexistent")?, FakePeer(4))
            .await;
        assert_eq!(unknown_session, Err(FakePeer(4)));
        Ok(())
    }

    #[tokio::test]
    async fn should_enforce_pending_session_limit_and_free_slot_on_cancel()
    -> Result<(), Box<dyn Error>> {
        let config = MailboxConfig {
            max_pending_sessions_per_mailbox: 2,
            ..MailboxConfig::default()
        };
        let registry = new_registry(config);
        let mailbox = MailboxId::new("mailbox-limit")?;
        let _registration = registry.register_plugin(mailbox.clone()).await;

        let first = registry
            .request_app_session(&mailbox, phone()?)
            .await
            .map_err(|err| format!("unexpected error: {err:?}"))?;
        let _second = registry
            .request_app_session(&mailbox, phone()?)
            .await
            .map_err(|err| format!("unexpected error: {err:?}"))?;

        let third = registry.request_app_session(&mailbox, phone()?).await;
        assert_eq!(third.err(), Some(AppSessionError::TooManyPendingSessions));

        assert!(
            registry
                .cancel_pending_session(&mailbox, &first.session_id)
                .await
        );
        assert!(
            !registry
                .cancel_pending_session(&mailbox, &first.session_id)
                .await
        );

        let retry = registry.request_app_session(&mailbox, phone()?).await;
        assert!(retry.is_ok(), "expected slot to open after cancellation");
        Ok(())
    }

    #[tokio::test]
    async fn should_free_pending_slots_on_replacement_and_keep_new_sessions_on_old_unregister()
    -> Result<(), Box<dyn Error>> {
        let config = MailboxConfig {
            max_pending_sessions_per_mailbox: 1,
            ..MailboxConfig::default()
        };
        let registry = new_registry(config);
        let mailbox = MailboxId::new("mailbox-reconnect")?;
        let first = registry.register_plugin(mailbox.clone()).await;
        let _abandoned = registry
            .request_app_session(&mailbox, phone()?)
            .await
            .map_err(|err| format!("unexpected error: {err:?}"))?;

        let _second = registry.register_plugin(mailbox.clone()).await;
        let pending = registry
            .request_app_session(&mailbox, phone()?)
            .await
            .map_err(|err| format!("unexpected error: {err:?}"))?;
        registry
            .unregister_plugin(&mailbox, first.registration_id)
            .await;

        let attach = registry
            .attach_plugin_data(&mailbox, &pending.session_id, FakePeer(7))
            .await;
        assert_eq!(attach, Ok(()));
        assert_eq!(pending.peer_rx.await?, Ok(FakePeer(7)));
        Ok(())
    }

    #[tokio::test]
    async fn should_limit_pending_sessions_per_mailbox_and_report_their_total()
    -> Result<(), Box<dyn Error>> {
        let config = MailboxConfig {
            max_pending_sessions_per_mailbox: 1,
            ..MailboxConfig::default()
        };
        let registry = new_registry(config);
        let busy = MailboxId::new("mailbox-busy")?;
        let other = MailboxId::new("mailbox-other")?;
        let _busy_registration = registry.register_plugin(busy.clone()).await;
        let _other_registration = registry.register_plugin(other.clone()).await;

        let first = registry.request_app_session(&busy, phone()?).await;
        let excess = registry.request_app_session(&busy, phone()?).await;
        let elsewhere = registry.request_app_session(&other, phone()?).await;

        assert!(first.is_ok());
        assert_eq!(excess.err(), Some(AppSessionError::TooManyPendingSessions));
        assert!(elsewhere.is_ok());
        assert_eq!(registry.counts(), Some((2, 2, 0)));
        Ok(())
    }

    #[tokio::test]
    async fn should_fail_a_rejected_session_at_once_and_free_its_pending_slot()
    -> Result<(), Box<dyn Error>> {
        let config = MailboxConfig {
            max_pending_sessions_per_mailbox: 1,
            ..MailboxConfig::default()
        };
        let registry = new_registry(config);
        let mailbox = MailboxId::new("mailbox-reject")?;
        let _registration = registry.register_plugin(mailbox.clone()).await;
        let pending = registry
            .request_app_session(&mailbox, phone()?)
            .await
            .map_err(|err| format!("unexpected error: {err:?}"))?;

        let rejected = registry
            .reject_pending_session(
                &mailbox,
                &pending.session_id,
                SessionRejection::Unauthorized,
            )
            .await;

        assert!(rejected);
        assert_eq!(pending.peer_rx.await?, Err(SessionRejection::Unauthorized));
        let attach = registry
            .attach_plugin_data(&mailbox, &pending.session_id, FakePeer(5))
            .await;
        assert_eq!(attach, Err(FakePeer(5)));
        let retry = registry.request_app_session(&mailbox, phone()?).await;
        assert!(retry.is_ok(), "expected slot to open after rejection");
        Ok(())
    }

    #[tokio::test]
    async fn should_keep_a_session_pending_when_another_mailbox_rejects_it()
    -> Result<(), Box<dyn Error>> {
        let registry = new_registry(MailboxConfig::default());
        let mailbox = MailboxId::new("mailbox-owner")?;
        let other = MailboxId::new("mailbox-other")?;
        let _registration = registry.register_plugin(mailbox.clone()).await;
        let _other_registration = registry.register_plugin(other.clone()).await;
        let pending = registry
            .request_app_session(&mailbox, phone()?)
            .await
            .map_err(|err| format!("unexpected error: {err:?}"))?;

        let rejected = registry
            .reject_pending_session(&other, &pending.session_id, SessionRejection::Busy)
            .await;

        assert!(!rejected);
        let attach = registry
            .attach_plugin_data(&mailbox, &pending.session_id, FakePeer(6))
            .await;
        assert_eq!(attach, Ok(()));
        assert_eq!(pending.peer_rx.await?, Ok(FakePeer(6)));
        Ok(())
    }

    #[tokio::test]
    async fn should_return_peer_when_app_dropped_before_plugin_attaches()
    -> Result<(), Box<dyn Error>> {
        let registry = new_registry(MailboxConfig::default());
        let mailbox = MailboxId::new("mailbox-abandoned")?;
        let _registration = registry.register_plugin(mailbox.clone()).await;

        let pending = registry
            .request_app_session(&mailbox, phone()?)
            .await
            .map_err(|err| format!("unexpected error: {err:?}"))?;
        let session_id = pending.session_id.clone();
        drop(pending);

        let attach = registry
            .attach_plugin_data(&mailbox, &session_id, FakePeer(9))
            .await;

        assert_eq!(attach, Err(FakePeer(9)));
        Ok(())
    }
}
