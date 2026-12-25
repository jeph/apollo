use std::collections::HashMap;
use std::fmt;
use std::net::IpAddr;
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use base64::Engine;
use base64::engine::general_purpose::URL_SAFE_NO_PAD;
use sha2::{Digest, Sha256};

use super::domain::{Challenge, Delivery, Kind, Notification, Push, PushSender};
use super::grants::{FID_BYTES, FillRandom, GrantKeys};
use super::quota::Quota;
use crate::mailbox::domain::DeviceId;

const PROOF_TIMEOUT: Duration = Duration::from_secs(60);
const MAX_PENDING: usize = 256;

#[derive(Clone, Copy)]
pub(crate) struct Origin<'a> {
    pub mailbox: &'a str,
    pub source: IpAddr,
}

pub(crate) struct Enrollment {
    device: DeviceId,
    fid: String,
    request: String,
}

impl Enrollment {
    pub(crate) fn new(device: String, fid: String, request: String) -> Option<Self> {
        if fid.len() != FID_BYTES
            || !fid
                .bytes()
                .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'-' | b'_'))
            || URL_SAFE_NO_PAD.decode_slice(&request, &mut [0; 32]).ok()? != 32
        {
            return None;
        }
        Some(Self {
            device: DeviceId::new(device).ok()?,
            fid,
            request,
        })
    }

    fn binding(&self, mailbox: &str) -> String {
        fingerprint(&format!(
            "apollo-push-v1\n{mailbox}\n{}\n{}\n{}",
            self.device.as_str(),
            self.fid,
            self.request
        ))
    }
}

fn fingerprint(text: &str) -> String {
    URL_SAFE_NO_PAD.encode(Sha256::digest(text))
}

pub(crate) enum Request {
    Begin {
        enrollment: Enrollment,
        grant: Option<String>,
    },
    Confirm {
        enrollment: Enrollment,
        challenge: String,
    },
    Notify {
        device: DeviceId,
        grant: String,
        conversation_id: String,
        kind: Kind,
        message_id: Option<i64>,
        preview: Option<String>,
    },
}

pub(crate) enum Response {
    Delivery(Delivery),
    Authorized(bool),
    Issued(String),
}

pub(crate) enum Action {
    Respond(Response),
    Send(Push),
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum PushError {
    Disabled,
    Busy,
    InvalidProof,
    Unavailable,
}

struct Pending {
    expires: Instant,
    proof: [u8; 32],
}

impl Challenge {
    pub(crate) fn reservation(&self) -> ([u8; 32], [u8; 32]) {
        (
            Sha256::digest(&self.fid).into(),
            proof(&self.binding, &self.challenge),
        )
    }
}

fn proof(binding: &str, challenge: &str) -> [u8; 32] {
    Sha256::new()
        .chain_update(binding)
        .chain_update(challenge)
        .finalize()
        .into()
}

#[derive(Default)]
struct State {
    pending: HashMap<[u8; 32], Pending>,
    quota: Quota,
}

pub struct PushService {
    pub(crate) sender: Arc<dyn PushSender>,
    keys: GrantKeys,
    fill: FillRandom,
    state: Mutex<State>,
}

impl fmt::Debug for PushService {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("PushService").finish_non_exhaustive()
    }
}

impl PushService {
    pub(super) fn new(sender: Arc<dyn PushSender>, keys: GrantKeys, fill: FillRandom) -> Self {
        Self {
            sender,
            keys,
            fill,
            state: Mutex::default(),
        }
    }

    pub(crate) fn prepare(
        &self,
        origin: Origin<'_>,
        request: Request,
        now: Instant,
    ) -> Result<Action, PushError> {
        let mailbox = origin.mailbox;
        match request {
            Request::Begin { enrollment, grant } => {
                if grant
                    .as_deref()
                    .and_then(|g| {
                        self.keys
                            .destination(mailbox, enrollment.device.as_str(), g)
                    })
                    .as_ref()
                    == Some(&enrollment.fid)
                {
                    return Ok(Action::Respond(Response::Authorized(true)));
                }
                self.begin(origin, enrollment, now)
            }
            Request::Confirm {
                enrollment,
                challenge,
            } => {
                let fid: [u8; 32] = Sha256::digest(&enrollment.fid).into();
                let submitted = proof(&enrollment.binding(mailbox), &challenge);
                let mut state = self.state.lock().map_err(|_| PushError::Unavailable)?;
                let pending = state.pending.get(&fid).ok_or(PushError::InvalidProof)?;
                if now >= pending.expires || pending.proof != submitted {
                    return Err(PushError::InvalidProof);
                }
                state.pending.remove(&fid);
                drop(state);
                let grant = self
                    .keys
                    .issue(
                        mailbox,
                        enrollment.device.as_str(),
                        &enrollment.fid,
                        self.fill,
                    )
                    .ok_or(PushError::Unavailable)?;
                Ok(Action::Respond(Response::Issued(grant)))
            }
            Request::Notify {
                device,
                grant,
                conversation_id,
                kind,
                message_id,
                preview,
            } => {
                let Some(fid) = self.keys.destination(mailbox, device.as_str(), &grant) else {
                    return Ok(Action::Respond(Response::Delivery(Delivery::Unregistered)));
                };
                let mailbox_key = Sha256::digest(mailbox).into();
                let destination = Sha256::digest(&fid).into();
                if !self
                    .state
                    .lock()
                    .map_err(|_| PushError::Unavailable)?
                    .quota
                    .notification(now, mailbox_key, destination)
                {
                    return Err(PushError::Busy);
                }
                let pairing = fingerprint(&format!(
                    "apollo-pairing-v1\n{mailbox}\n{}",
                    device.as_str()
                ));
                Ok(Action::Send(Push::Notification(Notification {
                    fid,
                    pairing,
                    conversation_id,
                    kind,
                    message_id,
                    preview,
                })))
            }
        }
    }

    fn begin(
        &self,
        origin: Origin<'_>,
        enrollment: Enrollment,
        now: Instant,
    ) -> Result<Action, PushError> {
        let fid = Sha256::digest(&enrollment.fid).into();
        let mailbox = Sha256::digest(origin.mailbox).into();
        let binding = enrollment.binding(origin.mailbox);
        let mut bytes = [0; 32];
        (self.fill)(&mut bytes).map_err(|_| PushError::Unavailable)?;
        let challenge = URL_SAFE_NO_PAD.encode(bytes);
        let mut state = self.state.lock().map_err(|_| PushError::Unavailable)?;
        state.pending.retain(|_, pending| pending.expires > now);
        if state.pending.len() >= MAX_PENDING
            || state.pending.contains_key(&fid)
            || !state.quota.challenge(now, origin.source, mailbox, fid)
        {
            return Err(PushError::Busy);
        }
        state.pending.insert(
            fid,
            Pending {
                expires: now + PROOF_TIMEOUT,
                proof: proof(&binding, &challenge),
            },
        );
        drop(state);
        Ok(Action::Send(Push::Challenge(Challenge {
            fid: enrollment.fid,
            push_request: enrollment.request,
            challenge,
            binding,
        })))
    }

    pub(crate) fn cancel_challenge(&self, destination: [u8; 32], submitted: [u8; 32]) {
        if let Ok(mut state) = self.state.lock()
            && state
                .pending
                .get(&destination)
                .is_some_and(|pending| pending.proof == submitted)
        {
            state.pending.remove(&destination);
        }
    }

    #[cfg(test)]
    pub(crate) fn for_test(sender: Arc<dyn PushSender>) -> Result<Self, &'static str> {
        Ok(Self::new(sender, test_keys()?, aws_lc_rs::rand::fill))
    }
}

#[cfg(test)]
fn test_keys() -> Result<GrantKeys, &'static str> {
    use base64::engine::general_purpose::STANDARD;
    GrantKeys::parse(&STANDARD.encode([42; 32]), "test".into())
}

#[cfg(test)]
pub(crate) fn test_grant(mailbox: &str, device: &str, fid: &str) -> Result<String, &'static str> {
    test_keys()?
        .issue(mailbox, device, fid, aws_lc_rs::rand::fill)
        .ok_or("grant issuance failed")
}
