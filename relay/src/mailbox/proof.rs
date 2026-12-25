use std::time::Duration;

use axum::body::Bytes;
use axum::extract::ws::{Message, WebSocket};
use base64::engine::general_purpose::URL_SAFE_NO_PAD;
use curve25519_dalek::montgomery::MontgomeryPoint;
use sha2::Sha256;
use tokio::time;

use super::domain::{MAX_IDENTIFIER_LEN, MailboxId, SessionId};
use super::ws::{self, RelayClose};

const PROTOCOL: &str = "Noise_NK_25519_ChaChaPoly_SHA256";
const MAILBOX_PREFIX: &[u8] = b"apollo-mailbox-v1:";
const HANDSHAKE_OVERHEAD: usize = 32 + 16;

pub(super) async fn control(socket: &mut WebSocket, timeout: Duration) -> Option<MailboxId> {
    authenticate(
        socket,
        timeout,
        b"apollo-relay-v1:control",
        |mailbox, payload| payload.is_empty().then_some(mailbox),
    )
    .await
}

pub(super) async fn data(
    socket: &mut WebSocket,
    timeout: Duration,
) -> Option<(MailboxId, SessionId)> {
    authenticate(
        socket,
        timeout,
        b"apollo-relay-v1:data",
        |mailbox, payload| {
            let session = SessionId::new(str::from_utf8(payload).ok()?).ok()?;
            Some((mailbox, session))
        },
    )
    .await
}

async fn authenticate<T>(
    socket: &mut WebSocket,
    timeout: Duration,
    context: &[u8],
    accept: impl FnOnce(MailboxId, &[u8]) -> Option<T>,
) -> Option<T> {
    let result = time::timeout(timeout, handshake(socket, context, accept)).await;
    if let Ok(Some(identity)) = result {
        return Some(identity);
    }
    tracing::debug!(
        timed_out = result.is_err(),
        "plugin authentication rejected"
    );
    ws::close_socket(socket, RelayClose::AuthenticationFailed).await;
    None
}

async fn handshake<T>(
    socket: &mut WebSocket,
    context: &[u8],
    accept: impl FnOnce(MailboxId, &[u8]) -> Option<T>,
) -> Option<T> {
    use base64::Engine;
    use sha2::Digest;

    let Message::Binary(key) = socket.recv().await?.ok()? else {
        return None;
    };
    let public: [u8; 32] = key.as_ref().try_into().ok()?;
    if MontgomeryPoint(public).mul_clamped([0; 32]).to_bytes() == [0; 32] {
        return None;
    }
    let mut state = snow::Builder::new(PROTOCOL.parse().ok()?)
        .prologue(context)
        .ok()?
        .remote_public_key(&public)
        .ok()?
        .build_initiator()
        .ok()?;
    let mut challenge = [0; HANDSHAKE_OVERHEAD];
    state.write_message(&[], &mut challenge).ok()?;
    socket
        .send(Message::Binary(Bytes::copy_from_slice(&challenge)))
        .await
        .ok()?;
    let Message::Binary(reply) = socket.recv().await?.ok()? else {
        return None;
    };
    if !(HANDSHAKE_OVERHEAD..=HANDSHAKE_OVERHEAD + MAX_IDENTIFIER_LEN).contains(&reply.len()) {
        return None;
    }
    let mut payload = [0; MAX_IDENTIFIER_LEN];
    let size = state.read_message(&reply, &mut payload).ok()?;
    if !state.is_handshake_finished() {
        return None;
    }
    let digest = Sha256::new()
        .chain_update(MAILBOX_PREFIX)
        .chain_update(public)
        .finalize();
    let mailbox = MailboxId::new(URL_SAFE_NO_PAD.encode(digest)).ok()?;
    accept(mailbox, payload.get(..size)?)
}

pub(super) async fn acknowledge(socket: &mut WebSocket) -> bool {
    matches!(
        time::timeout(ws::WRITE_TIMEOUT, socket.send(Message::Text("ok".into()))).await,
        Ok(Ok(()))
    )
}
