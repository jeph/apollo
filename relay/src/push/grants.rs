use aws_lc_rs::aead::{self, Aad, LessSafeKey, Nonce, UnboundKey};
use base64::Engine;
use base64::engine::general_purpose::{STANDARD, URL_SAFE_NO_PAD};
use sha2::{Digest, Sha256};

const VERSION: &str = "v1.";
const NONCE_BYTES: usize = 12;
pub(super) const FID_BYTES: usize = 22;
pub(super) type FillRandom = fn(&mut [u8]) -> Result<(), aws_lc_rs::error::Unspecified>;
const TAG_BYTES: usize = 16;
const INVALID_KEY: &str = "expected one or two base64-encoded 32-byte push grant keys";

pub(super) struct GrantKeys {
    active: LessSafeKey,
    previous: Option<LessSafeKey>,
    project: String,
}

fn decode_key(line: &str) -> Result<LessSafeKey, &'static str> {
    let bytes = STANDARD.decode(line).map_err(|_| INVALID_KEY)?;
    UnboundKey::new(&aead::AES_256_GCM, &bytes)
        .map(LessSafeKey::new)
        .map_err(|_| INVALID_KEY)
}

impl GrantKeys {
    pub(super) fn parse(keys: &str, project: String) -> Result<Self, &'static str> {
        let mut lines = keys.lines();
        let active = decode_key(lines.next().ok_or(INVALID_KEY)?)?;
        let previous = lines.next().map(decode_key).transpose()?;
        if lines.next().is_some() {
            return Err(INVALID_KEY);
        }
        Ok(Self {
            active,
            previous,
            project,
        })
    }

    fn context(&self, mailbox: &str, device: &str) -> Aad<[u8; 32]> {
        let digest: [u8; 32] = Sha256::new()
            .chain_update(b"apollo-grant-v1\n")
            .chain_update(&self.project)
            .chain_update(b"\n")
            .chain_update(mailbox)
            .chain_update(b"\n")
            .chain_update(device)
            .finalize()
            .into();
        Aad::from(digest)
    }

    pub(super) fn issue(
        &self,
        mailbox: &str,
        device: &str,
        fid: &str,
        fill: FillRandom,
    ) -> Option<String> {
        let mut nonce = [0; NONCE_BYTES];
        fill(&mut nonce).ok()?;
        let mut bytes = Vec::with_capacity(NONCE_BYTES + FID_BYTES + TAG_BYTES);
        bytes.extend_from_slice(&nonce);
        bytes.extend_from_slice(fid.as_bytes());
        let tag = self
            .active
            .seal_in_place_separate_tag(
                Nonce::assume_unique_for_key(nonce),
                self.context(mailbox, device),
                bytes.get_mut(NONCE_BYTES..)?,
            )
            .ok()?;
        bytes.extend_from_slice(tag.as_ref());
        let mut grant = String::with_capacity(72);
        grant.push_str(VERSION);
        URL_SAFE_NO_PAD.encode_string(bytes, &mut grant);
        Some(grant)
    }

    pub(super) fn destination(&self, mailbox: &str, device: &str, grant: &str) -> Option<String> {
        let mut bytes = [0; NONCE_BYTES + FID_BYTES + TAG_BYTES];
        if URL_SAFE_NO_PAD
            .decode_slice(grant.strip_prefix(VERSION)?, &mut bytes)
            .ok()?
            != bytes.len()
        {
            return None;
        }
        let (nonce, ciphertext) = bytes.split_first_chunk::<NONCE_BYTES>()?;
        let encrypted: &[u8; FID_BYTES + TAG_BYTES] = ciphertext.try_into().ok()?;
        for key in std::iter::once(&self.active).chain(&self.previous) {
            let mut buffer = *encrypted;
            if let Ok(fid) = key.open_in_place(
                Nonce::assume_unique_for_key(*nonce),
                self.context(mailbox, device),
                &mut buffer,
            ) {
                return std::str::from_utf8(fid).ok().map(str::to_owned);
            }
        }
        None
    }
}

#[cfg(test)]
mod grant_keys {
    use super::*;

    #[test]
    fn should_survive_restarts_and_key_overlap_but_reject_other_projects_and_pairings()
    -> Result<(), &'static str> {
        let first = STANDARD.encode([1; 32]);
        let next = STANDARD.encode([2; 32]);
        let fid = "c123456789012345678901";
        let grant = GrantKeys::parse(&first, "project".into())?
            .issue("mailbox", "device", fid, aws_lc_rs::rand::fill)
            .ok_or("seal failed")?;
        let rotated = format!("{next}\n{first}\n");
        for config in [&first, &rotated] {
            let keys = GrantKeys::parse(config, "project".into())?;
            assert_eq!(
                keys.destination("mailbox", "device", &grant).as_deref(),
                Some(fid)
            );
            assert_eq!(keys.destination("other", "device", &grant), None);
            assert_eq!(keys.destination("mailbox", "other", &grant), None);
        }
        for keys in [
            GrantKeys::parse(&first, "other".into())?,
            GrantKeys::parse(&next, "project".into())?,
        ] {
            assert_eq!(keys.destination("mailbox", "device", &grant), None);
        }
        Ok(())
    }

    #[test]
    fn should_refuse_missing_malformed_and_excess_keys() {
        let key = STANDARD.encode([3; 32]);
        for file in ["", "abc", "YQ==", &format!("{key}\n{key}\n{key}")] {
            assert!(GrantKeys::parse(file, "project".into()).is_err());
        }
    }
}
