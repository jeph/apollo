use std::net::IpAddr;
use std::sync::Arc;
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::Duration;

use axum::Extension;
use axum::Json;
use axum::Router;
use axum::body::Bytes;
use axum::extract::Path;
use axum::extract::Query;
use axum::extract::State;
use axum::extract::ws::CloseFrame;
use axum::extract::ws::Message;
use axum::extract::ws::Utf8Bytes;
use axum::extract::ws::WebSocket;
use axum::extract::ws::WebSocketUpgrade;
use axum::http::HeaderMap;
use axum::http::StatusCode;
use axum::http::header::AUTHORIZATION;
use axum::response::IntoResponse;
use axum::response::Response;
use axum::routing::get;
use base64::Engine;
use base64::engine::general_purpose::URL_SAFE_NO_PAD;
use futures_util::stream::FuturesUnordered;
use futures_util::stream::SplitSink;
use futures_util::stream::SplitStream;
use futures_util::{Sink, SinkExt, Stream, StreamExt};
use serde::Deserialize;
use serde::Serialize;
use tokio::sync::{Semaphore, mpsc};
use tokio::time;

use crate::admission::{Connection, Role};
use crate::mailbox::control_rpc;
use crate::mailbox::control_rpc::ControlAction;
use crate::mailbox::domain::AppIdentity;
use crate::mailbox::domain::AppSessionError;
use crate::mailbox::domain::DeviceId;
use crate::mailbox::domain::MAX_APP_HANDSHAKE_BYTES;
use crate::mailbox::domain::MailboxConfig;
use crate::mailbox::domain::MailboxId;
use crate::mailbox::domain::MailboxRegistry;
use crate::mailbox::domain::PairingChallengeId;
use crate::mailbox::domain::PendingAppSession;
use crate::mailbox::domain::PendingSessionFailure;
use crate::mailbox::domain::PluginControlCommand;
use crate::mailbox::domain::SessionAttachError;
use crate::mailbox::domain::SessionId;
use crate::mailbox::domain::SessionRejection;
use crate::mailbox::heartbeat::{DataHeartbeat, Heartbeat, Incoming, Tick};
use crate::mailbox::proof;
use crate::push::PushService;
use crate::push::authorization::{
    Action, Origin, PushError, Request as PushRequest, Response as PushResponse,
};
use crate::push::domain::{Delivery, Push};

const CONTROL_QUEUE_CAPACITY: usize = 32;
const DELIVERY_BUDGET: Duration = Duration::from_secs(15);
pub(super) const WRITE_TIMEOUT: Duration = Duration::from_secs(20);
const CLOSE_TIMEOUT: Duration = Duration::from_secs(2);
const CLOSE_CODE_AUTHENTICATION_FAILED: u16 = 1008;
const MAX_CONCURRENT_PUSHES: usize = 64;
const HANDSHAKE_SCHEME: &str = "Noise ";

pub const CLOSE_CODE_PROTOCOL_ERROR: u16 = 1002;
pub const CLOSE_CODE_UNSUPPORTED_DATA: u16 = 1003;
pub const CLOSE_CODE_APP_REFUSED: u16 = 4403;
pub const CLOSE_CODE_PLUGIN_OFFLINE: u16 = 4404;
pub const CLOSE_CODE_PLUGIN_CONNECT_TIMEOUT: u16 = 4408;
pub const CLOSE_CODE_PLUGIN_REPLACED: u16 = 4409;
pub const CLOSE_CODE_SESSION_NOT_FOUND: u16 = 4410;
pub const CLOSE_CODE_TOO_MANY_PENDING_SESSIONS: u16 = 4413;

#[derive(Debug, Deserialize)]
struct AppConnectQuery {
    device_id: Option<String>,
    challenge_id: Option<String>,
}

impl AppConnectQuery {
    fn identity(self) -> Result<AppIdentity, Response> {
        let identity = match (self.device_id, self.challenge_id) {
            (Some(device), None) => DeviceId::new(device).map(AppIdentity::Device),
            (None, Some(challenge)) => {
                PairingChallengeId::new(challenge).map(AppIdentity::PairingChallenge)
            }
            _ => {
                return Err(bad_request_response(
                    "exactly one of device_id or challenge_id is required",
                ));
            }
        };
        identity.map_err(|error| bad_request_response(&error.to_string()))
    }
}

#[derive(Debug, Serialize)]
struct ErrorResponseDto {
    error: String,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(super) enum RelayClose {
    AuthenticationFailed,
    Unresponsive,
    SessionLimit,
    ControlBackpressure,
    UnsupportedDataFrame,
    UnsupportedControlFrame,
    PrematureFrame,
    AppRefused,
    PluginOffline,
    PluginConnectTimeout,
    PluginReplaced,
    SessionNotFound,
    TooManyPendingSessions,
}

impl RelayClose {
    const fn code(self) -> u16 {
        match self {
            Self::UnsupportedDataFrame | Self::UnsupportedControlFrame => {
                CLOSE_CODE_UNSUPPORTED_DATA
            }
            Self::AuthenticationFailed => CLOSE_CODE_AUTHENTICATION_FAILED,
            Self::Unresponsive => 1001,
            Self::ControlBackpressure => 1013,
            Self::PrematureFrame => CLOSE_CODE_PROTOCOL_ERROR,
            Self::AppRefused => CLOSE_CODE_APP_REFUSED,
            Self::PluginOffline => CLOSE_CODE_PLUGIN_OFFLINE,
            Self::PluginConnectTimeout => CLOSE_CODE_PLUGIN_CONNECT_TIMEOUT,
            Self::PluginReplaced => CLOSE_CODE_PLUGIN_REPLACED,
            Self::SessionNotFound => CLOSE_CODE_SESSION_NOT_FOUND,
            Self::TooManyPendingSessions | Self::SessionLimit => {
                CLOSE_CODE_TOO_MANY_PENDING_SESSIONS
            }
        }
    }

    const fn reason(self) -> &'static str {
        match self {
            Self::UnsupportedDataFrame => "only binary frames are supported",
            Self::UnsupportedControlFrame => "control channel accepts text JSON-RPC frames only",
            Self::AuthenticationFailed => "plugin authentication failed",
            Self::Unresponsive => "heartbeat timeout",
            Self::SessionLimit => "mailbox session limit reached",
            Self::ControlBackpressure => "control queue full",
            Self::PrematureFrame => "frame sent before the handshake reply",
            Self::AppRefused => "plugin refused the connection",
            Self::PluginOffline => "plugin not registered",
            Self::PluginConnectTimeout => "plugin did not connect in time",
            Self::PluginReplaced => "replaced by newer plugin connection",
            Self::SessionNotFound => "session not found",
            Self::TooManyPendingSessions => "too many pending sessions",
        }
    }

    const fn into_frame(self) -> CloseFrame {
        CloseFrame {
            code: self.code(),
            reason: Utf8Bytes::from_static(self.reason()),
        }
    }
}

#[derive(Debug)]
enum RendezvousOutcome {
    Paired(Box<WebSocket>),
    CloseApp(RelayClose),
    AppDisconnected,
}

#[derive(Debug)]
enum DirectionEnd {
    PeerClosed(Option<CloseFrame>),
    UnsupportedTextFrame,
    TransportEnded,
    DestinationExpired,
}

#[derive(Default)]
struct Activity {
    last_minute: AtomicU64,
    queue_high_water: AtomicU64,
    queue_full: AtomicU64,
    busy: AtomicU64,
    issued: AtomicU64,
    rejected: AtomicU64,
    delivery_timeouts: AtomicU64,
    expired: AtomicU64,
    sessions_rejected: AtomicU64,
}

struct ControlState {
    registry: Arc<MailboxRegistry<WebSocket>>,
    push: Option<PushService>,
    push_slots: Semaphore,
    activity: Activity,
    started: time::Instant,
}

enum ControlReply<F> {
    Immediate(Option<String>),
    Pending(F),
}

impl ControlState {
    fn report(&self) {
        let minute = self.started.elapsed().as_secs() / 60;
        let activity = &self.activity;
        if activity.last_minute.fetch_max(minute, Ordering::Relaxed) >= minute {
            return;
        }
        let Some((plugins, pending, sessions)) = self.registry.counts() else {
            return;
        };
        tracing::info!(
            plugins,
            pending,
            sessions,
            free_push_slots = self.push_slots.available_permits(),
            push_busy = activity.busy.swap(0, Ordering::Relaxed),
            grants_issued = activity.issued.swap(0, Ordering::Relaxed),
            push_rejected = activity.rejected.swap(0, Ordering::Relaxed),
            delivery_timeouts = activity.delivery_timeouts.swap(0, Ordering::Relaxed),
            control_queue_peak = activity.queue_high_water.swap(0, Ordering::Relaxed),
            control_queue_full = activity.queue_full.swap(0, Ordering::Relaxed),
            control_expired = activity.expired.swap(0, Ordering::Relaxed),
            sessions_rejected = activity.sessions_rejected.swap(0, Ordering::Relaxed),
            "mailbox activity"
        );
    }

    fn enqueue(&self, outgoing: &mpsc::Sender<Message>, frame: Message) -> Result<(), RelayClose> {
        if outgoing.try_send(frame).is_err() {
            self.activity.queue_full.fetch_add(1, Ordering::Relaxed);
            return Err(RelayClose::ControlBackpressure);
        }
        let depth = outgoing.max_capacity() - outgoing.capacity();
        self.activity
            .queue_high_water
            .fetch_max(depth as u64, Ordering::Relaxed);
        Ok(())
    }

    fn delivery_slots<'a>(
        &'a self,
        request: &PushRequest,
        mailbox_slots: &'a Semaphore,
    ) -> Result<Option<[tokio::sync::SemaphorePermit<'a>; 2]>, PushError> {
        if matches!(request, PushRequest::Confirm { .. }) {
            return Ok(None);
        }
        let mailbox = mailbox_slots.try_acquire().map_err(|_| PushError::Busy)?;
        let global = self.push_slots.try_acquire().map_err(|_| PushError::Busy)?;
        Ok(Some([mailbox, global]))
    }

    async fn handle<'a>(
        &'a self,
        action: ControlAction,
        mailbox: &MailboxId,
        source: IpAddr,
        mailbox_slots: &'a Semaphore,
    ) -> ControlReply<impl Future<Output = Option<String>> + 'a> {
        match action {
            ControlAction::Reply(reply) => ControlReply::Immediate(Some(reply)),
            ControlAction::Reject {
                session_id,
                rejection,
            } => {
                self.reject_session(mailbox, &session_id, rejection).await;
                ControlReply::Immediate(None)
            }
            ControlAction::Push { id, request } => {
                let origin = Origin {
                    mailbox: mailbox.as_str(),
                    source,
                };
                self.dispatch(id, request, origin, mailbox_slots)
            }
        }
    }

    async fn reject_session(
        &self,
        mailbox: &MailboxId,
        session_id: &SessionId,
        rejection: SessionRejection,
    ) {
        if self
            .registry
            .reject_pending_session(mailbox, session_id, rejection)
            .await
        {
            self.activity
                .sessions_rejected
                .fetch_add(1, Ordering::Relaxed);
        }
    }

    fn dispatch<'a>(
        &'a self,
        id: serde_json::Value,
        request: PushRequest,
        origin: Origin<'_>,
        mailbox_slots: &'a Semaphore,
    ) -> ControlReply<impl Future<Output = Option<String>> + 'a> {
        let prepared = self
            .push
            .as_ref()
            .ok_or(PushError::Disabled)
            .and_then(|service| {
                let slots = self.delivery_slots(&request, mailbox_slots)?;
                let action = service.prepare(origin, request, time::Instant::now().into_std())?;
                Ok((service, action, slots))
            });
        let response = match prepared {
            Ok((_, Action::Respond(response), _)) => Ok(response),
            Ok((service, Action::Send(push), slots)) => {
                return ControlReply::Pending(async move {
                    let _slots = slots;
                    let outcome = self.deliver(service, push).await;
                    control_rpc::encode_push_response(id, outcome)
                });
            }
            Err(error) => Err(error),
        };
        let counter = match &response {
            Err(PushError::Busy) => Some(&self.activity.busy),
            Ok(PushResponse::Issued(_)) => Some(&self.activity.issued),
            Ok(PushResponse::Delivery(Delivery::DeadToken)) | Err(PushError::InvalidProof) => {
                Some(&self.activity.rejected)
            }
            _ => None,
        };
        if let Some(counter) = counter {
            counter.fetch_add(1, Ordering::Relaxed);
        }
        ControlReply::Immediate(control_rpc::encode_push_response(id, response))
    }

    async fn deliver(&self, service: &PushService, push: Push) -> Result<PushResponse, PushError> {
        let reservation = match &push {
            Push::Challenge(challenge) => Some(challenge.reservation()),
            Push::Notification(_) => None,
        };
        let delivery = time::timeout(DELIVERY_BUDGET, service.sender.send(push))
            .await
            .unwrap_or_else(|_| {
                self.activity
                    .delivery_timeouts
                    .fetch_add(1, Ordering::Relaxed);
                Delivery::Failed
            });
        match (reservation, delivery) {
            (Some(_), Delivery::Sent) => Ok(PushResponse::Authorized(false)),
            (Some((destination, proof)), _) => {
                service.cancel_challenge(destination, proof);
                Err(PushError::Unavailable)
            }
            (None, status) => Ok(PushResponse::Delivery(status)),
        }
    }
}

pub fn router(registry: Arc<MailboxRegistry<WebSocket>>, push: Option<PushService>) -> Router {
    let control = Arc::new(ControlState {
        registry: Arc::clone(&registry),
        push,
        push_slots: Semaphore::new(MAX_CONCURRENT_PUSHES),
        started: time::Instant::now(),
        activity: Activity::default(),
    });
    Router::new()
        .route(
            "/v2/plugin/control",
            get(upgrade_plugin_control).with_state(control),
        )
        .route("/v2/plugin/data", get(upgrade_plugin_data))
        .route("/v2/app/{mailbox_id}", get(upgrade_app_data))
        .with_state(registry)
}

fn bounded_socket(ws: WebSocketUpgrade, max_bytes: usize) -> WebSocketUpgrade {
    const BUFFER: usize = 8 * 1024;
    ws.read_buffer_size(BUFFER)
        .write_buffer_size(0)
        .max_write_buffer_size(max_bytes + BUFFER)
        .max_message_size(max_bytes)
        .max_frame_size(max_bytes)
}

async fn upgrade_plugin_control(
    ws: WebSocketUpgrade,
    Extension(connection): Extension<Connection>,
    headers: HeaderMap,
    State(control): State<Arc<ControlState>>,
) -> Response {
    let source = match connection.admit(&headers, Role::Control) {
        Ok(source) => source,
        Err(status) => return status.into_response(),
    };
    let config = control.registry.config();
    let max_bytes = config.max_control_message_bytes;

    bounded_socket(ws, max_bytes).on_upgrade(move |mut socket| async move {
        let Some(mailbox) = proof::control(&mut socket, config.proof_timeout).await else {
            connection.authentication_failed();
            return;
        };
        connection.established();
        handle_plugin_control(socket, mailbox, source, control).await;
    })
}

async fn upgrade_plugin_data(
    ws: WebSocketUpgrade,
    Extension(connection): Extension<Connection>,
    headers: HeaderMap,
    State(registry): State<Arc<MailboxRegistry<WebSocket>>>,
) -> Response {
    if let Err(status) = connection.admit(&headers, Role::Data) {
        return status.into_response();
    }
    let config = registry.config();
    let max_bytes = config.max_data_message_bytes;

    bounded_socket(ws, max_bytes).on_upgrade(move |mut socket| async move {
        let Some((mailbox, session)) = proof::data(&mut socket, config.proof_timeout).await else {
            connection.authentication_failed();
            return;
        };
        connection.established();
        handle_plugin_data(socket, mailbox, session, registry, connection).await;
    })
}

async fn upgrade_app_data(
    ws: WebSocketUpgrade,
    Extension(connection): Extension<Connection>,
    headers: HeaderMap,
    Path(raw_mailbox_id): Path<String>,
    Query(query): Query<AppConnectQuery>,
    State(registry): State<Arc<MailboxRegistry<WebSocket>>>,
) -> Response {
    if let Err(status) = connection.admit(&headers, Role::App) {
        return status.into_response();
    }
    let mailbox_id = match MailboxId::new(raw_mailbox_id) {
        Ok(id) => id,
        Err(error) => return bad_request_response(&error.to_string()),
    };
    let Some(handshake) = app_handshake(&headers) else {
        return bad_request_response("a Noise handshake is required");
    };
    let identity = match query.identity() {
        Ok(identity) => identity,
        Err(response) => return response,
    };
    let max_bytes = registry.config().max_data_message_bytes;

    bounded_socket(ws, max_bytes).on_upgrade(move |socket| {
        handle_app_data(
            socket, mailbox_id, identity, handshake, registry, connection,
        )
    })
}

fn app_handshake(headers: &HeaderMap) -> Option<Bytes> {
    let credentials = headers.get(AUTHORIZATION)?.to_str().ok()?;
    let message = URL_SAFE_NO_PAD
        .decode(credentials.strip_prefix(HANDSHAKE_SCHEME)?)
        .ok()?;
    (1..=MAX_APP_HANDSHAKE_BYTES)
        .contains(&message.len())
        .then(|| message.into())
}

fn bad_request_response(message: &str) -> Response {
    (
        StatusCode::BAD_REQUEST,
        Json(ErrorResponseDto {
            error: message.to_owned(),
        }),
    )
        .into_response()
}

async fn handle_plugin_control(
    mut socket: WebSocket,
    mailbox_id: MailboxId,
    source: IpAddr,
    control: Arc<ControlState>,
) {
    let registration = control.registry.register_plugin(mailbox_id.clone()).await;
    let registration_id = registration.registration_id;

    tracing::info!(
        registration_id = registration_id.as_u64(),
        "plugin control websocket registered"
    );

    let close = tokio::select! {
        biased;
        _ = registration.replaced => {
            tracing::info!(
                registration_id = registration_id.as_u64(),
                "plugin control websocket replaced by newer connection"
            );
            Some(RelayClose::PluginReplaced)
        }
        reason = control_loop(&mut socket, registration.commands, &control, &mailbox_id, source, &registration.push_slots) => reason,
    };
    if let Some(reason) = close {
        close_socket(&mut socket, reason).await;
    }

    control
        .registry
        .unregister_plugin(&mailbox_id, registration_id)
        .await;
    tracing::info!(
        registration_id = registration_id.as_u64(),
        "plugin control websocket unregistered"
    );
}

async fn control_loop(
    socket: &mut WebSocket,
    commands: mpsc::Receiver<PluginControlCommand>,
    control: &ControlState,
    mailbox: &MailboxId,
    source: IpAddr,
    mailbox_slots: &Semaphore,
) -> Option<RelayClose> {
    if !proof::acknowledge(socket).await {
        return None;
    }
    let (writer, reader) = socket.split();
    drive_control(
        reader,
        writer,
        commands,
        control,
        mailbox,
        source,
        mailbox_slots,
    )
    .await
}

async fn send_frame(writer: &mut (impl Sink<Message> + Unpin), frame: Message) -> bool {
    let Ok(result) = time::timeout(WRITE_TIMEOUT, writer.send(frame)).await else {
        tracing::debug!("websocket write timeout");
        return false;
    };
    result.is_ok()
}

async fn write_control(
    mut writer: impl Sink<Message> + Unpin,
    mut outgoing: mpsc::Receiver<Message>,
) {
    while let Some(frame) = outgoing.recv().await {
        if !send_frame(&mut writer, frame).await {
            return;
        }
    }
}

async fn drive_control<E>(
    mut reader: impl Stream<Item = Result<Message, E>> + Unpin,
    writer: impl Sink<Message> + Unpin,
    mut commands: mpsc::Receiver<PluginControlCommand>,
    control: &ControlState,
    mailbox: &MailboxId,
    source: IpAddr,
    mailbox_slots: &Semaphore,
) -> Option<RelayClose> {
    let (outgoing, queued) = mpsc::channel(CONTROL_QUEUE_CAPACITY);
    let writer = write_control(writer, queued);
    tokio::pin!(writer);
    let mut pushes = FuturesUnordered::new();
    let mut heartbeat = Heartbeat::new(control.registry.config());
    loop {
        let reply = tokio::select! {
            () = &mut writer => return None,
            tick = heartbeat.tick() => {
                if tick == Tick::Expired {
                    control.activity.expired.fetch_add(1,Ordering::Relaxed);
                    return Some(RelayClose::Unresponsive);
                }
                control.report();
                if let Err(close) = control.enqueue(&outgoing,Message::Ping(Bytes::new())) {return Some(close);}
                continue;
            }
            command = commands.recv() => {
                let Ok(payload) = control_rpc::encode_control_command(&command?) else {
                    tracing::error!("failed to serialize control command");
                    continue;
                };
                Some(payload)
            }
            Some(response) = pushes.next(), if !pushes.is_empty() => response,
            frame = reader.next() => {
                heartbeat.received();
                let text = match frame?.ok()? {
                    Message::Text(text) => text,
                    Message::Binary(_) => return Some(RelayClose::UnsupportedControlFrame),
                    Message::Ping(_) | Message::Pong(_) => continue,
                    Message::Close(_) => return None,
                };
                let Some(action) = control_rpc::handle_incoming_message(&text) else {
                    continue;
                };
                match control.handle(action, mailbox, source, mailbox_slots).await {
                    ControlReply::Pending(pending) => {
                        pushes.push(pending);
                        continue;
                    }
                    ControlReply::Immediate(reply) => reply,
                }
            }
        };
        if let Some(payload) = reply
            && let Err(close) = control.enqueue(&outgoing, Message::Text(payload.into()))
        {
            return Some(close);
        }
    }
}

async fn handle_plugin_data(
    socket: WebSocket,
    mailbox_id: MailboxId,
    session_id: SessionId,
    registry: Arc<MailboxRegistry<WebSocket>>,
    connection: Connection,
) {
    match registry
        .attach_plugin_data(&mailbox_id, &session_id, socket)
        .await
    {
        Ok(()) => {
            connection.refund_upgrade();
            tracing::debug!("plugin data websocket attached to pending app session");
        }
        Err((SessionAttachError::SessionNotFound, mut returned_socket)) => {
            tracing::debug!("plugin data websocket rejected: session not found");
            close_socket(&mut returned_socket, RelayClose::SessionNotFound).await;
        }
    }
}

async fn handle_app_data(
    mut app_socket: WebSocket,
    mailbox_id: MailboxId,
    identity: AppIdentity,
    handshake: Bytes,
    registry: Arc<MailboxRegistry<WebSocket>>,
    connection: Connection,
) {
    let Some(_session) = registry.reserve_session(&mailbox_id) else {
        tracing::debug!("mailbox session limit reached");
        close_socket(&mut app_socket, RelayClose::SessionLimit).await;
        return;
    };
    let pending = match registry.request_app_session(&mailbox_id, identity).await {
        Ok(pending) => pending,
        Err(AppSessionError::PluginOffline) => {
            tracing::debug!("app rejected: plugin offline");
            close_socket(&mut app_socket, RelayClose::PluginOffline).await;
            return;
        }
        Err(AppSessionError::TooManyPendingSessions) => {
            tracing::warn!("app rejected: too many pending sessions");
            close_socket(&mut app_socket, RelayClose::TooManyPendingSessions).await;
            return;
        }
    };

    let session_id = pending.session_id.clone();
    tracing::debug!("app session waiting for plugin data websocket");

    let outcome = wait_for_plugin_peer(&mut app_socket, pending, registry.config()).await;
    let mut plugin_socket = match outcome {
        RendezvousOutcome::Paired(plugin_socket) => *plugin_socket,
        RendezvousOutcome::CloseApp(reason) => {
            registry.cancel_pending_session(&session_id).await;
            close_socket(&mut app_socket, reason).await;
            return;
        }
        RendezvousOutcome::AppDisconnected => {
            registry.cancel_pending_session(&session_id).await;
            return;
        }
    };

    connection.established();
    if !proof::acknowledge(&mut plugin_socket).await {
        close_socket(&mut app_socket, RelayClose::PluginOffline).await;
        return;
    }
    if !send_frame(&mut plugin_socket, Message::Binary(handshake)).await {
        let _ = time::timeout(CLOSE_TIMEOUT, app_socket.send(Message::Close(None))).await;
        return;
    }

    bridge_binary_sockets(app_socket, plugin_socket, registry.config()).await;
}

async fn wait_for_plugin_peer(
    app_socket: &mut WebSocket,
    pending: PendingAppSession<WebSocket>,
    config: MailboxConfig,
) -> RendezvousOutcome {
    let mut peer_rx = pending.peer_rx;
    let timeout = time::sleep(config.connect_timeout);
    tokio::pin!(timeout);

    loop {
        tokio::select! {
            biased;
            peer_result = &mut peer_rx => {
                return match peer_result {
                    Ok(Ok(plugin_socket)) => RendezvousOutcome::Paired(Box::new(plugin_socket)),
                    Ok(Err(PendingSessionFailure::PluginOffline)) | Err(_) => {
                        RendezvousOutcome::CloseApp(RelayClose::PluginOffline)
                    }
                    Ok(Err(PendingSessionFailure::Rejected(SessionRejection::Unauthorized))) => {
                        RendezvousOutcome::CloseApp(RelayClose::AppRefused)
                    }
                    Ok(Err(PendingSessionFailure::Rejected(SessionRejection::Busy))) => {
                        RendezvousOutcome::CloseApp(RelayClose::SessionLimit)
                    }
                };
            }
            () = &mut timeout => {
                return RendezvousOutcome::CloseApp(RelayClose::PluginConnectTimeout);
            }
            maybe_message = app_socket.recv() => {
                match maybe_message {
                    Some(Ok(Message::Binary(_) | Message::Text(_))) => {
                        return RendezvousOutcome::CloseApp(RelayClose::PrematureFrame);
                    }
                    Some(Ok(Message::Ping(_) | Message::Pong(_))) => {}
                    Some(Ok(Message::Close(_)) | Err(_)) | None => {
                        return RendezvousOutcome::AppDisconnected;
                    }
                }
            }
        }
    }
}

async fn bridge_binary_sockets(
    app_socket: WebSocket,
    plugin_socket: WebSocket,
    config: MailboxConfig,
) {
    let (mut app_tx, mut app_rx) = app_socket.split();
    let (mut plugin_tx, mut plugin_rx) = plugin_socket.split();

    let app = DataHeartbeat::new(config);
    let plugin = DataHeartbeat::new(config);
    let close = tokio::select! {
        end = forward_binary_direction(&mut app_rx, &app, &mut plugin_tx, &plugin) => {
            finalize_bridge_close(&mut app_tx, &mut plugin_tx, end)
        }
        end = forward_binary_direction(&mut plugin_rx, &plugin, &mut app_tx, &app) => {
            finalize_bridge_close(&mut plugin_tx, &mut app_tx, end)
        }
    };
    let _ = time::timeout(CLOSE_TIMEOUT, close).await;
}

async fn forward_binary_direction(
    source: &mut SplitStream<WebSocket>,
    source_heartbeat: &DataHeartbeat,
    destination: &mut SplitSink<WebSocket, Message>,
    destination_heartbeat: &DataHeartbeat,
) -> DirectionEnd {
    let tick = destination_heartbeat.tick();
    tokio::pin!(tick);
    loop {
        let item = tokio::select! {
            biased;
            event = &mut tick => {
                if event == Tick::Expired {
                    tracing::debug!("data heartbeat expired");
                    return DirectionEnd::DestinationExpired;
                }
                if !send_frame(destination, Message::Ping(Bytes::new())).await {
                    return DirectionEnd::TransportEnded;
                }
                tick.set(destination_heartbeat.tick());
                continue;
            }
            item = source.next() => item,
        };
        match item {
            Some(Ok(frame @ Message::Binary(_))) => {
                source_heartbeat.received(Incoming::Data).await;
                if !send_frame(destination, frame).await {
                    return DirectionEnd::TransportEnded;
                }
                destination_heartbeat.sent().await;
            }
            Some(Ok(Message::Ping(_))) => source_heartbeat.received(Incoming::Ping).await,
            Some(Ok(Message::Pong(_))) => source_heartbeat.received(Incoming::Pong).await,
            Some(Ok(Message::Text(_))) => return DirectionEnd::UnsupportedTextFrame,
            Some(Ok(Message::Close(frame))) => return DirectionEnd::PeerClosed(frame),
            Some(Err(_)) | None => return DirectionEnd::TransportEnded,
        }
    }
}

async fn finalize_bridge_close(
    ended_tx: &mut SplitSink<WebSocket, Message>,
    other_tx: &mut SplitSink<WebSocket, Message>,
    end: DirectionEnd,
) {
    match end {
        DirectionEnd::PeerClosed(frame) => {
            let _ = other_tx
                .send(Message::Close(sanitize_close_frame(frame)))
                .await;
            let _ = other_tx.close().await;
        }
        DirectionEnd::UnsupportedTextFrame => {
            let frame = RelayClose::UnsupportedDataFrame.into_frame();
            let _ = ended_tx.send(Message::Close(Some(frame))).await;
            let _ = ended_tx.close().await;
            let _ = other_tx.send(Message::Close(None)).await;
            let _ = other_tx.close().await;
        }
        DirectionEnd::DestinationExpired => {
            let _ = ended_tx.send(Message::Close(None)).await;
            let _ = ended_tx.close().await;
        }
        DirectionEnd::TransportEnded => {
            let _ = other_tx.send(Message::Close(None)).await;
            let _ = other_tx.close().await;
        }
    }
}

fn sanitize_close_frame(frame: Option<CloseFrame>) -> Option<CloseFrame> {
    frame.filter(|frame| is_sendable_close_code(frame.code))
}

const fn is_sendable_close_code(code: u16) -> bool {
    matches!(code, 1000..=4999) && !matches!(code, 1004 | 1005 | 1006 | 1015)
}

pub(super) async fn close_socket(socket: &mut WebSocket, close: RelayClose) {
    let _ = time::timeout(
        CLOSE_TIMEOUT,
        socket.send(Message::Close(Some(close.into_frame()))),
    )
    .await;
}

#[cfg(test)]
mod mailbox_ws {
    use std::error::Error;
    use std::net::SocketAddr;
    use std::pin::Pin;
    use std::sync::Arc;
    use std::time::Duration;

    use axum::extract::ws::WebSocket;
    use axum::http::header::AUTHORIZATION;
    use base64::Engine;
    use base64::engine::general_purpose::URL_SAFE_NO_PAD;
    use futures_util::SinkExt;
    use futures_util::StreamExt;
    use serde_json::Value;
    use serde_json::json;
    use sha2::{Digest, Sha256};
    use snow::{Builder, Keypair};
    use tokio::net::TcpListener;
    use tokio::sync::{mpsc, oneshot};
    use tokio_tungstenite::MaybeTlsStream;
    use tokio_tungstenite::WebSocketStream;
    use tokio_tungstenite::connect_async;
    use tokio_tungstenite::tungstenite::Bytes as TungsteniteBytes;
    use tokio_tungstenite::tungstenite::Error as WsError;
    use tokio_tungstenite::tungstenite::Message as ClientMessage;
    use tokio_tungstenite::tungstenite::client::IntoClientRequest;
    use tokio_tungstenite::tungstenite::handshake::client::Request;
    use tokio_tungstenite::tungstenite::protocol::CloseFrame as ClientCloseFrame;
    use tokio_tungstenite::tungstenite::protocol::frame::coding::CloseCode as ClientCloseCode;

    use super::CLOSE_CODE_APP_REFUSED;
    use super::CLOSE_CODE_PLUGIN_CONNECT_TIMEOUT;
    use super::CLOSE_CODE_PLUGIN_OFFLINE;
    use super::CLOSE_CODE_PLUGIN_REPLACED;
    use super::CLOSE_CODE_SESSION_NOT_FOUND;
    use super::CLOSE_CODE_TOO_MANY_PENDING_SESSIONS;
    use super::CLOSE_CODE_UNSUPPORTED_DATA;
    use super::router;
    use super::{CLOSE_CODE_AUTHENTICATION_FAILED, MAX_CONCURRENT_PUSHES};
    use crate::mailbox::domain::MAX_PUSHES_PER_MAILBOX;
    use crate::mailbox::domain::MailboxConfig;
    use crate::mailbox::domain::MailboxId;
    use crate::mailbox::domain::MailboxRegistry;
    use crate::mailbox::random_id::RandomSessionIdGenerator;
    use crate::push::PushService;
    use crate::push::authorization::{Origin, test_grant};
    use crate::push::domain::{Delivery, Kind, Notification, Push, PushSender};
    use crate::server;

    type ClientWs = WebSocketStream<MaybeTlsStream<tokio::net::TcpStream>>;
    const TEST_TIMEOUT: Duration = Duration::from_secs(3);
    type PushAttempt = (Push, oneshot::Sender<Delivery>);
    type PushAttempts = mpsc::UnboundedReceiver<PushAttempt>;

    struct TestPushSender(mpsc::UnboundedSender<PushAttempt>);

    impl PushSender for TestPushSender {
        fn send(&self, push: Push) -> Pin<Box<dyn Future<Output = Delivery> + Send + '_>> {
            Box::pin(async move {
                let (complete, outcome) = oneshot::channel();
                if self.0.send((push, complete)).is_err() {
                    return Delivery::Failed;
                }
                outcome.await.unwrap_or(Delivery::Failed)
            })
        }
    }

    const PHONE: &str = "?device_id=phone-1";
    const HANDSHAKE: &[u8] = &[0xde, 0xad, 0xbe, 0xef];
    const NOISE: &str = "Noise_NK_25519_ChaChaPoly_SHA256";
    const CONTROL: &str = "control";
    const DATA: &str = "data";

    fn keypair() -> Result<Keypair, Box<dyn Error>> {
        Ok(Builder::new(NOISE.parse()?).generate_keypair()?)
    }

    fn proof(
        keys: &Keypair,
        role: &str,
        challenge: &[u8],
        payload: &[u8],
    ) -> Result<Vec<u8>, snow::Error> {
        let mut responder = Builder::new(NOISE.parse()?)
            .local_private_key(&keys.private)?
            .prologue(format!("apollo-relay-v2:{role}").as_bytes())?
            .build_responder()?;
        assert_eq!(responder.read_message(challenge, &mut [])?, 0);
        let mut response = vec![0; 48 + payload.len()];
        let len = responder.write_message(payload, &mut response)?;
        response.truncate(len);
        Ok(response)
    }

    struct TestRelay {
        addr: SocketAddr,
        keys: Keypair,
        mailbox: String,
        shutdown_tx: Option<oneshot::Sender<()>>,
        task: tokio::task::JoinHandle<std::io::Result<()>>,
    }

    impl TestRelay {
        async fn start(config: MailboxConfig) -> Result<Self, Box<dyn Error>> {
            Self::start_with_sender(config, None).await
        }

        async fn with_push() -> Result<(Self, PushAttempts), Box<dyn Error>> {
            let (sender, attempts) = mpsc::unbounded_channel();
            let relay = Self::start_with_sender(
                MailboxConfig::default(),
                Some(Arc::new(TestPushSender(sender))),
            )
            .await?;
            Ok((relay, attempts))
        }

        async fn start_with_sender(
            config: MailboxConfig,
            push: Option<Arc<dyn PushSender>>,
        ) -> Result<Self, Box<dyn Error>> {
            Self::start_with_limits(config, push, crate::admission::Limits::default()).await
        }

        async fn start_with_limits(
            config: MailboxConfig,
            push: Option<Arc<dyn PushSender>>,
            limits: crate::admission::Limits,
        ) -> Result<Self, Box<dyn Error>> {
            let keys = keypair()?;
            let mailbox = URL_SAFE_NO_PAD.encode(
                Sha256::new()
                    .chain_update(b"apollo-mailbox-v1:")
                    .chain_update(&keys.public)
                    .finalize(),
            );
            let listener = TcpListener::bind("127.0.0.1:0").await?;
            let addr = listener.local_addr()?;
            let registry = Arc::new(MailboxRegistry::<WebSocket>::new(
                config,
                Arc::new(RandomSessionIdGenerator),
            ));
            let app = router(registry, push.map(PushService::for_test).transpose()?);
            let (shutdown_tx, shutdown_rx) = oneshot::channel::<()>();

            let task = tokio::spawn(async move {
                server::serve(
                    listener,
                    app,
                    async move {
                        let _ = shutdown_rx.await;
                    },
                    limits,
                )
                .await
            });

            Ok(Self {
                addr,
                keys,
                mailbox,
                shutdown_tx: Some(shutdown_tx),
                task,
            })
        }

        fn ws_url(&self, path: &str) -> String {
            format!("ws://{}{path}", self.addr)
        }

        fn app_request(
            &self,
            mailbox_and_identity: &str,
            handshake: &[u8],
        ) -> Result<Request, Box<dyn Error>> {
            let mut request = self
                .ws_url(&format!("/v2/app/{mailbox_and_identity}"))
                .into_client_request()?;
            let credentials = format!("Noise {}", URL_SAFE_NO_PAD.encode(handshake));
            request
                .headers_mut()
                .insert(AUTHORIZATION, credentials.parse()?);
            Ok(request)
        }

        async fn app(&self, query: &str) -> Result<ClientWs, Box<dyn Error>> {
            let request = self.app_request(&format!("{}{query}", self.mailbox), HANDSHAKE)?;
            let (ws, _) = connect_async(request).await?;
            Ok(ws)
        }

        async fn challenge(
            &self,
            keys: &Keypair,
            role: &str,
        ) -> Result<(ClientWs, TungsteniteBytes), Box<dyn Error>> {
            let (mut ws, _) = connect_async(self.ws_url(&format!("/v2/plugin/{role}"))).await?;
            ws.send(ClientMessage::binary(keys.public.clone())).await?;
            match next_message(&mut ws).await? {
                ClientMessage::Binary(challenge) => Ok((ws, challenge)),
                other => Err(format!("expected binary Noise challenge, got {other:?}").into()),
            }
        }

        async fn prove(
            &self,
            keys: &Keypair,
            role: &str,
            payload: &[u8],
        ) -> Result<ClientWs, Box<dyn Error>> {
            let (mut ws, challenge) = self.challenge(keys, role).await?;
            ws.send(ClientMessage::binary(proof(
                keys, role, &challenge, payload,
            )?))
            .await?;
            Ok(ws)
        }

        async fn control(&self) -> Result<ClientWs, Box<dyn Error>> {
            let mut ws = self.prove(&self.keys, CONTROL, &[]).await?;
            assert_ready(&mut ws).await?;
            Ok(ws)
        }

        async fn data(&self, session: &str) -> Result<ClientWs, Box<dyn Error>> {
            let mut ws = self.prove(&self.keys, DATA, session.as_bytes()).await?;
            assert_ready(&mut ws).await?;
            assert_eq!(
                next_message(&mut ws).await?,
                ClientMessage::binary(HANDSHAKE)
            );
            Ok(ws)
        }

        async fn stop(mut self) -> Result<(), Box<dyn Error>> {
            if let Some(tx) = self.shutdown_tx.take() {
                let _ = tx.send(());
            }
            self.task.await??;
            Ok(())
        }
    }

    async fn next_message(ws: &mut ClientWs) -> Result<ClientMessage, Box<dyn Error>> {
        let item = tokio::time::timeout(TEST_TIMEOUT, ws.next())
            .await?
            .ok_or("websocket stream ended unexpectedly")?;
        Ok(item?)
    }

    async fn assert_ready(ws: &mut ClientWs) -> Result<(), Box<dyn Error>> {
        assert_eq!(next_message(ws).await?, ClientMessage::Text("ok".into()));
        Ok(())
    }

    async fn next_session(control: &mut ClientWs) -> Result<String, Box<dyn Error>> {
        let notification = read_json_text(control).await?;
        assert_eq!(notification.get("method"), Some(&json!("app_connect")));
        Ok(notification
            .pointer("/params/session_id")
            .and_then(Value::as_str)
            .ok_or("missing session_id")?
            .to_owned())
    }

    async fn read_close_code(ws: &mut ClientWs) -> Result<u16, Box<dyn Error>> {
        match next_message(ws).await? {
            ClientMessage::Close(Some(frame)) => Ok(u16::from(frame.code)),
            other => Err(format!("expected Close frame with code, got {other:?}").into()),
        }
    }

    async fn read_json_text(ws: &mut ClientWs) -> Result<Value, Box<dyn Error>> {
        match next_message(ws).await? {
            ClientMessage::Text(text) => Ok(serde_json::from_str(&text)?),
            other => Err(format!("expected Text frame, got {other:?}").into()),
        }
    }

    #[tokio::test]
    async fn should_expire_silent_plugin_proofs_and_allow_a_new_connection()
    -> Result<(), Box<dyn Error>> {
        let relay = TestRelay::start(MailboxConfig {
            proof_timeout: Duration::from_millis(300),
            ..MailboxConfig::default()
        })
        .await?;
        let (mut pending, _) = relay.challenge(&relay.keys, CONTROL).await?;
        let (mut data, _) = relay.challenge(&relay.keys, DATA).await?;
        assert_eq!(
            read_close_code(&mut pending).await?,
            CLOSE_CODE_AUTHENTICATION_FAILED
        );
        assert_eq!(
            read_close_code(&mut data).await?,
            CLOSE_CODE_AUTHENTICATION_FAILED
        );
        let mut control = relay.control().await?;
        let _app = relay.app(PHONE).await?;
        let ticket = next_session(&mut control).await?;
        let _peer = relay.data(&ticket).await?;
        relay.stop().await
    }

    #[tokio::test]
    async fn should_keep_the_session_limit_across_control_replacement_and_recover_on_close()
    -> Result<(), Box<dyn Error>> {
        let relay = TestRelay::start(MailboxConfig {
            max_sessions_per_mailbox: 1,
            ..MailboxConfig::default()
        })
        .await?;
        let mut control = relay.control().await?;
        let mut app = relay.app(PHONE).await?;
        let ticket = next_session(&mut control).await?;
        let mut data = relay.data(&ticket).await?;
        let mut new_control = relay.control().await?;
        assert_eq!(
            read_close_code(&mut control).await?,
            CLOSE_CODE_PLUGIN_REPLACED
        );
        let mut excess = relay.app(PHONE).await?;
        assert_eq!(
            read_close_code(&mut excess).await?,
            CLOSE_CODE_TOO_MANY_PENDING_SESSIONS
        );
        app.close(None).await?;
        assert!(matches!(
            next_message(&mut data).await?,
            ClientMessage::Close(_)
        ));
        let _app = relay.app(PHONE).await?;
        let second = next_session(&mut new_control).await?;
        let _data = relay.data(&second).await?;
        relay.stop().await
    }

    #[tokio::test]
    async fn should_close_the_bridge_without_forwarding_an_oversized_noise_frame()
    -> Result<(), Box<dyn Error>> {
        let relay = TestRelay::start(MailboxConfig::default()).await?;
        let mut control = relay.control().await?;
        let mut app = relay.app(PHONE).await?;
        let ticket = next_session(&mut control).await?;
        let mut data = relay.data(&ticket).await?;
        app.send(ClientMessage::binary(vec![1; 65_536])).await?;
        assert!(matches!(
            next_message(&mut data).await?,
            ClientMessage::Close(_)
        ));
        relay.stop().await
    }
    #[tokio::test]
    async fn should_free_pending_capacity_after_closing_an_app_that_sends_before_the_reply()
    -> Result<(), Box<dyn Error>> {
        let relay = TestRelay::start(MailboxConfig {
            max_pending_sessions_per_mailbox: 1,
            ..MailboxConfig::default()
        })
        .await?;
        let mut control = relay.control().await?;
        let mut app = relay.app(PHONE).await?;
        let _ticket = next_session(&mut control).await?;
        app.send(ClientMessage::binary(b"early".as_slice())).await?;
        assert_eq!(
            read_close_code(&mut app).await?,
            super::CLOSE_CODE_PROTOCOL_ERROR
        );
        let _next = relay.app(PHONE).await?;
        let ticket = next_session(&mut control).await?;
        let _peer = relay.data(&ticket).await?;
        relay.stop().await
    }

    #[tokio::test]
    async fn should_keep_ponging_bridges_and_close_the_surviving_side_when_a_peer_goes_silent()
    -> Result<(), Box<dyn Error>> {
        let config = MailboxConfig::default().with_limits(|key| match key {
            "RELAY_PING_INTERVAL_MS" => Some("100".to_owned()),
            "RELAY_LIVENESS_TIMEOUT_MS" => Some("500".to_owned()),
            _ => None,
        })?;
        let relay = TestRelay::start(config).await?;
        let mut control = relay.control().await?;
        let mut app = relay.app(PHONE).await?;
        let ticket = next_session(&mut control).await?;
        let mut data = relay.data(&ticket).await?;
        for _ in 0..7 {
            tokio::try_join!(
                answer_ping(&mut app),
                answer_ping(&mut data),
                answer_ping(&mut control)
            )?;
        }
        let frame = ClientMessage::binary(b"awake".as_slice());
        app.send(frame.clone()).await?;
        assert_eq!(next_message(&mut data).await?, frame);
        tokio::time::timeout(TEST_TIMEOUT, async {
            loop {
                match next_message(&mut app).await? {
                    ClientMessage::Ping(_) => app.flush().await?,
                    ClientMessage::Close(_) => return Ok::<_, Box<dyn Error>>(()),
                    other => return Err(format!("unexpected frame {other:?}").into()),
                }
            }
        })
        .await??;
        relay.stop().await
    }

    async fn answer_ping(ws: &mut ClientWs) -> Result<(), Box<dyn Error>> {
        assert!(matches!(next_message(ws).await?, ClientMessage::Ping(_)));
        ws.flush().await?;
        Ok(())
    }

    #[tokio::test(start_paused = true)]
    async fn should_disconnect_an_unresponsive_control_socket() -> Result<(), &'static str> {
        let (control, _attempts) = single_slot()?;
        let (_commands, command_rx) = mpsc::channel(1);
        let slots = tokio::sync::Semaphore::new(1);
        let reason = super::drive_control(
            request_stream(vec![]),
            futures_util::sink::drain(),
            command_rx,
            &control,
            &origin_mailbox()?,
            ORIGIN.source,
            &slots,
        )
        .await;
        assert_eq!(reason, Some(super::RelayClose::Unresponsive));
        Ok(())
    }
    #[tokio::test]
    async fn should_close_app_with_plugin_offline_code_when_no_plugin_is_registered()
    -> Result<(), Box<dyn Error>> {
        let relay = TestRelay::start(MailboxConfig::default()).await?;

        let (mut app_ws, _) =
            connect_async(relay.app_request(&format!("missing-mailbox{PHONE}"), HANDSHAKE)?)
                .await?;
        let close_code = read_close_code(&mut app_ws).await?;

        assert_eq!(close_code, CLOSE_CODE_PLUGIN_OFFLINE);
        relay.stop().await?;
        Ok(())
    }

    #[tokio::test]
    async fn should_signal_plugin_and_bridge_opaque_binary_frames_both_ways()
    -> Result<(), Box<dyn Error>> {
        let relay = TestRelay::start(MailboxConfig::default()).await?;

        let mut control_ws = relay.control().await?;
        let mut app_ws = relay.app("?device_id=iphone-15").await?;

        let notification = read_json_text(&mut control_ws).await?;
        let session_id = notification
            .pointer("/params/session_id")
            .and_then(Value::as_str)
            .ok_or("missing session_id in app_connect notification")?
            .to_owned();
        assert_eq!(
            notification,
            json!({
                "jsonrpc": "2.0",
                "method": "app_connect",
                "params": {
                    "session_id": session_id,
                    "mailbox_id": relay.mailbox,
                    "device_id": "iphone-15"
                }
            })
        );

        let mut plugin_ws = relay.data(&session_id).await?;

        let opaque_app_payload = vec![0x00, 0xff, 0xfe, 0x80, 0x01, 0x42];
        app_ws
            .send(ClientMessage::Binary(TungsteniteBytes::from(
                opaque_app_payload.clone(),
            )))
            .await?;
        assert_eq!(
            next_message(&mut plugin_ws).await?,
            ClientMessage::Binary(TungsteniteBytes::from(opaque_app_payload))
        );

        let noise_max_payload = vec![0xa5_u8; 65_535];
        plugin_ws
            .send(ClientMessage::Binary(TungsteniteBytes::from(
                noise_max_payload.clone(),
            )))
            .await?;
        assert_eq!(
            next_message(&mut app_ws).await?,
            ClientMessage::Binary(TungsteniteBytes::from(noise_max_payload))
        );

        app_ws
            .send(ClientMessage::Binary(TungsteniteBytes::new()))
            .await?;
        assert_eq!(
            next_message(&mut plugin_ws).await?,
            ClientMessage::Binary(TungsteniteBytes::new())
        );

        relay.stop().await?;
        Ok(())
    }

    async fn reject(control: &mut ClientWs, session: &str, reason: &str) -> Result<(), WsError> {
        let notification = json!({
            "jsonrpc": "2.0",
            "method": "app_reject",
            "params": { "session_id": session, "reason": reason }
        });
        send_json(control, &notification).await
    }

    #[tokio::test]
    async fn should_forward_the_pairing_challenge_and_close_a_refused_app_without_a_data_socket()
    -> Result<(), Box<dyn Error>> {
        let config = MailboxConfig {
            max_pending_sessions_per_mailbox: 1,
            ..MailboxConfig::default()
        };
        let relay = TestRelay::start(config).await?;
        let mut control = relay.control().await?;
        let mut stranger = relay.app("?challenge_id=q83vEjRWeJCrze8SNFZ4kA").await?;
        let notification = read_json_text(&mut control).await?;
        let session = notification
            .pointer("/params/session_id")
            .and_then(Value::as_str)
            .ok_or("missing session_id")?
            .to_owned();
        assert_eq!(
            notification,
            json!({
                "jsonrpc": "2.0",
                "method": "app_connect",
                "params": {
                    "session_id": session,
                    "mailbox_id": relay.mailbox,
                    "challenge_id": "q83vEjRWeJCrze8SNFZ4kA"
                }
            })
        );

        reject(&mut control, &session, "unauthorized").await?;

        assert_eq!(
            read_close_code(&mut stranger).await?,
            CLOSE_CODE_APP_REFUSED
        );
        let mut late = relay.prove(&relay.keys, DATA, session.as_bytes()).await?;
        assert_eq!(
            read_close_code(&mut late).await?,
            CLOSE_CODE_SESSION_NOT_FOUND
        );
        let mut phone = relay.app(PHONE).await?;
        let next = next_session(&mut control).await?;
        let mut data = relay.data(&next).await?;
        let frame = ClientMessage::binary(b"paired".as_slice());
        phone.send(frame.clone()).await?;
        assert_eq!(next_message(&mut data).await?, frame);
        relay.stop().await
    }

    #[tokio::test]
    async fn should_close_the_app_as_busy_when_the_plugin_is_at_capacity()
    -> Result<(), Box<dyn Error>> {
        let relay = TestRelay::start(MailboxConfig::default()).await?;
        let mut control = relay.control().await?;
        let mut app = relay.app(PHONE).await?;
        let session = next_session(&mut control).await?;

        reject(&mut control, &session, "busy").await?;

        assert_eq!(
            read_close_code(&mut app).await?,
            CLOSE_CODE_TOO_MANY_PENDING_SESSIONS
        );
        relay.stop().await
    }

    #[tokio::test]
    async fn should_keep_another_mailbox_session_pending_when_a_plugin_rejects_it()
    -> Result<(), Box<dyn Error>> {
        let relay = TestRelay::start(MailboxConfig::default()).await?;
        let mut control = relay.control().await?;
        let mut app = relay.app(PHONE).await?;
        let session = next_session(&mut control).await?;
        let mut other_control = relay.prove(&keypair()?, CONTROL, &[]).await?;
        assert_ready(&mut other_control).await?;

        reject(&mut other_control, &session, "unauthorized").await?;
        send_json(
            &mut other_control,
            &json!({"jsonrpc":"2.0", "id":1, "method":"ping"}),
        )
        .await?;
        read_json_text(&mut other_control).await?;

        let mut data = relay.data(&session).await?;
        let frame = ClientMessage::binary(b"still pending".as_slice());
        app.send(frame.clone()).await?;
        assert_eq!(next_message(&mut data).await?, frame);
        relay.stop().await
    }

    #[tokio::test]
    async fn should_not_spend_the_upgrade_budget_on_data_sockets_that_attach()
    -> Result<(), Box<dyn Error>> {
        let limits = crate::admission::Limits::from_env(|key| match key {
            "RELAY_UPGRADE_BURST" => Some("4".to_owned()),
            "RELAY_UPGRADES_PER_MINUTE" => Some("1".to_owned()),
            _ => None,
        })?;
        let relay = TestRelay::start_with_limits(MailboxConfig::default(), None, limits).await?;
        let mut control = relay.control().await?;
        let mut first_app = relay.app(PHONE).await?;
        let first = next_session(&mut control).await?;
        let mut first_data = relay.data(&first).await?;

        let mut second_app = relay.app(PHONE).await?;
        let second = next_session(&mut control).await?;
        let mut second_data = relay.data(&second).await?;

        let frame = ClientMessage::binary(b"budget".as_slice());
        first_app.send(frame.clone()).await?;
        assert_eq!(next_message(&mut first_data).await?, frame);
        second_app.send(frame.clone()).await?;
        assert_eq!(next_message(&mut second_data).await?, frame);
        let mut unknown = relay.prove(&relay.keys, DATA, b"unknown").await?;
        assert_eq!(
            read_close_code(&mut unknown).await?,
            CLOSE_CODE_SESSION_NOT_FOUND
        );
        let url = relay.ws_url("/v2/plugin/data");
        let Err(WsError::Http(response)) = connect_async(url).await else {
            return Err("expected the unattached data socket to stay charged".into());
        };
        assert_eq!(response.status().as_u16(), 429);
        relay.stop().await
    }

    #[tokio::test]
    async fn should_deliver_the_app_handshake_as_the_first_frame_to_the_plugin()
    -> Result<(), Box<dyn Error>> {
        let relay = TestRelay::start(MailboxConfig::default()).await?;
        let mut control = relay.control().await?;
        let largest = vec![0xa5; super::MAX_APP_HANDSHAKE_BYTES];
        let request = relay.app_request(&format!("{}{PHONE}", relay.mailbox), &largest)?;
        let (mut app, _) = connect_async(request).await?;
        let session = next_session(&mut control).await?;
        let mut plugin = relay.prove(&relay.keys, DATA, session.as_bytes()).await?;
        assert_ready(&mut plugin).await?;

        assert_eq!(
            next_message(&mut plugin).await?,
            ClientMessage::binary(largest)
        );
        let reply = ClientMessage::binary(b"reply".as_slice());
        plugin.send(reply.clone()).await?;
        assert_eq!(next_message(&mut app).await?, reply);
        relay.stop().await
    }

    #[tokio::test]
    async fn should_reject_a_missing_or_invalid_handshake_before_upgrade()
    -> Result<(), Box<dyn Error>> {
        let relay = TestRelay::start(MailboxConfig::default()).await?;
        let oversized = format!(
            "Noise {}",
            URL_SAFE_NO_PAD.encode(vec![0; super::MAX_APP_HANDSHAKE_BYTES + 1])
        );

        for credentials in [
            None,
            Some("Noise "),
            Some("Noise not*base64"),
            Some("Noise 3q2-7w=="),
            Some("Bearer 3q2-7w"),
            Some(oversized.as_str()),
        ] {
            let mut request = relay
                .ws_url(&format!("/v2/app/{}{PHONE}", relay.mailbox))
                .into_client_request()?;
            if let Some(credentials) = credentials {
                request
                    .headers_mut()
                    .insert(AUTHORIZATION, credentials.parse()?);
            }
            let Err(WsError::Http(response)) = connect_async(request).await else {
                return Err(format!("expected HTTP 400 for {credentials:?}").into());
            };
            assert_eq!(response.status().as_u16(), 400);
        }
        relay.stop().await
    }

    #[tokio::test]
    async fn should_close_app_with_timeout_code_when_plugin_never_opens_data_socket()
    -> Result<(), Box<dyn Error>> {
        let config = MailboxConfig {
            connect_timeout: Duration::from_millis(80),
            ..MailboxConfig::default()
        };
        let relay = TestRelay::start(config).await?;

        let mut control_ws = relay.control().await?;
        let mut app_ws = relay.app(PHONE).await?;
        let session_id = next_session(&mut control_ws).await?;

        let close_code = read_close_code(&mut app_ws).await?;
        assert_eq!(close_code, CLOSE_CODE_PLUGIN_CONNECT_TIMEOUT);

        let mut late_plugin_ws = relay
            .prove(&relay.keys, DATA, session_id.as_bytes())
            .await?;
        assert_eq!(
            read_close_code(&mut late_plugin_ws).await?,
            CLOSE_CODE_SESSION_NOT_FOUND
        );

        relay.stop().await?;
        Ok(())
    }

    #[tokio::test]
    async fn should_replace_existing_plugin_control_connection_and_fail_pending_app()
    -> Result<(), Box<dyn Error>> {
        let relay = TestRelay::start(MailboxConfig::default()).await?;

        let mut first_control = relay.control().await?;
        let mut first_app = relay.app(PHONE).await?;
        let first_session = next_session(&mut first_control).await?;

        let mut second_control = relay.control().await?;

        assert_eq!(
            read_close_code(&mut first_control).await?,
            CLOSE_CODE_PLUGIN_REPLACED
        );
        assert_eq!(
            read_close_code(&mut first_app).await?,
            CLOSE_CODE_PLUGIN_OFFLINE
        );

        let mut stale = relay
            .prove(&relay.keys, DATA, first_session.as_bytes())
            .await?;
        assert_eq!(
            read_close_code(&mut stale).await?,
            CLOSE_CODE_SESSION_NOT_FOUND
        );
        let _second_app = relay.app(PHONE).await?;
        let second_session = next_session(&mut second_control).await?;
        let _data = relay.data(&second_session).await?;

        relay.stop().await?;
        Ok(())
    }

    #[tokio::test]
    async fn should_reject_text_frames_on_data_channel_with_unsupported_data_code()
    -> Result<(), Box<dyn Error>> {
        let relay = TestRelay::start(MailboxConfig::default()).await?;

        let mut control_ws = relay.control().await?;
        let mut app_ws = relay.app(PHONE).await?;
        let session_id = next_session(&mut control_ws).await?;
        let mut plugin_ws = relay.data(&session_id).await?;

        app_ws
            .send(ClientMessage::Text("not binary".into()))
            .await?;

        assert_eq!(
            read_close_code(&mut app_ws).await?,
            CLOSE_CODE_UNSUPPORTED_DATA
        );
        let plugin_end = next_message(&mut plugin_ws).await?;
        assert!(
            matches!(plugin_end, ClientMessage::Close(_)),
            "expected peer close after text frame rejection, got {plugin_end:?}"
        );

        relay.stop().await?;
        Ok(())
    }

    #[tokio::test]
    async fn should_propagate_close_frame_to_peer_across_bridged_connection()
    -> Result<(), Box<dyn Error>> {
        let relay = TestRelay::start(MailboxConfig::default()).await?;

        let mut control_ws = relay.control().await?;
        let mut app_ws = relay.app(PHONE).await?;
        let session_id = next_session(&mut control_ws).await?;
        let mut plugin_ws = relay.data(&session_id).await?;

        app_ws
            .send(ClientMessage::Close(Some(ClientCloseFrame {
                code: ClientCloseCode::from(4000),
                reason: "app closing".into(),
            })))
            .await?;

        assert_eq!(read_close_code(&mut plugin_ws).await?, 4000);
        relay.stop().await?;
        Ok(())
    }

    #[tokio::test]
    async fn should_isolate_multiple_concurrent_apps_on_the_same_mailbox()
    -> Result<(), Box<dyn Error>> {
        let relay = TestRelay::start(MailboxConfig::default()).await?;

        let mut control_ws = relay.control().await?;
        let mut app_one = relay.app("?device_id=dev-1").await?;
        let mut app_two = relay.app("?device_id=dev-2").await?;

        let notif_a = read_json_text(&mut control_ws).await?;
        let notif_b = read_json_text(&mut control_ws).await?;

        let mut sessions_by_device = std::collections::HashMap::new();
        for notif in [notif_a, notif_b] {
            let device = notif
                .pointer("/params/device_id")
                .and_then(Value::as_str)
                .ok_or("missing device_id")?
                .to_owned();
            let session = notif
                .pointer("/params/session_id")
                .and_then(Value::as_str)
                .ok_or("missing session_id")?
                .to_owned();
            sessions_by_device.insert(device, session);
        }

        let session_one = sessions_by_device.get("dev-1").ok_or("missing dev-1")?;
        let session_two = sessions_by_device.get("dev-2").ok_or("missing dev-2")?;

        let mut plugin_one = relay.data(session_one).await?;
        let mut plugin_two = relay.data(session_two).await?;

        app_one
            .send(ClientMessage::Binary(TungsteniteBytes::from_static(
                b"from-app-1",
            )))
            .await?;
        app_two
            .send(ClientMessage::Binary(TungsteniteBytes::from_static(
                b"from-app-2",
            )))
            .await?;

        assert_eq!(
            next_message(&mut plugin_one).await?,
            ClientMessage::Binary(TungsteniteBytes::from_static(b"from-app-1"))
        );
        assert_eq!(
            next_message(&mut plugin_two).await?,
            ClientMessage::Binary(TungsteniteBytes::from_static(b"from-app-2"))
        );

        relay.stop().await?;
        Ok(())
    }

    #[tokio::test]
    async fn should_handle_control_jsonrpc_ping_over_websocket() -> Result<(), Box<dyn Error>> {
        let relay = TestRelay::start(MailboxConfig::default()).await?;
        let mut control_ws = relay.control().await?;

        control_ws
            .send(ClientMessage::Text(
                r#"{"jsonrpc":"2.0","id":7,"method":"ping"}"#.into(),
            ))
            .await?;
        let reply = read_json_text(&mut control_ws).await?;

        assert_eq!(
            reply,
            json!({
                "jsonrpc": "2.0",
                "id": 7,
                "result": { "ok": true }
            })
        );

        relay.stop().await?;
        Ok(())
    }

    async fn send_json(ws: &mut ClientWs, value: &Value) -> Result<(), WsError> {
        ws.send(ClientMessage::Text(value.to_string().into())).await
    }

    const ORIGIN: Origin<'static> = Origin {
        mailbox: "mailbox",
        source: std::net::IpAddr::V4(std::net::Ipv4Addr::LOCALHOST),
    };
    const DEVICE: &str = "device";
    const FID: &str = "c123456789012345678901";

    fn origin_mailbox() -> Result<MailboxId, &'static str> {
        MailboxId::new(ORIGIN.mailbox).map_err(|_| "invalid origin mailbox")
    }

    fn push_action(id: usize, mailbox: &str) -> Result<(Value, super::PushRequest), &'static str> {
        let raw = push_request(id, mailbox)?.to_string();
        match super::control_rpc::handle_incoming_message(&raw) {
            Some(super::ControlAction::Push { id, request }) => Ok((id, request)),
            _ => Err("invalid push request"),
        }
    }

    fn push_request(id: usize, mailbox: &str) -> Result<Value, &'static str> {
        let fid = format!("c{id:021}");
        Ok(json!({
            "jsonrpc": "2.0", "id": id, "method": "push",
            "params": {"device_id":DEVICE,"grant":test_grant(mailbox,DEVICE,&fid)?, "conversation_id": "thread-41", "kind": "reply"}
        }))
    }

    async fn next_push(attempts: &mut PushAttempts) -> Result<PushAttempt, Box<dyn Error>> {
        tokio::time::timeout(TEST_TIMEOUT, attempts.recv())
            .await?
            .ok_or_else(|| "push sender stopped".into())
    }

    #[tokio::test]
    async fn should_authorize_only_the_challenged_pairing_once_and_reuse_on_reconnect()
    -> Result<(), Box<dyn Error>> {
        let (relay, mut attempts) = TestRelay::with_push().await?;
        let mut control = relay.control().await?;
        let request = URL_SAFE_NO_PAD.encode([9; 32]);
        let begin = |grant: Option<&str>| json!({"jsonrpc":"2.0","method":"begin_push","id":1,"params":{"device_id":DEVICE,"fid":FID,"request_id":request,"grant":grant}});
        send_json(&mut control, &begin(None)).await?;
        let (Push::Challenge(proof), complete) = next_push(&mut attempts).await? else {
            return Err("expected challenge".into());
        };
        assert_eq!(proof.fid, FID);
        assert_eq!(proof.push_request, request);
        assert_eq!(
            proof.binding,
            URL_SAFE_NO_PAD.encode(Sha256::digest(format!(
                "apollo-push-v1\n{}\n{DEVICE}\n{FID}\n{request}",
                relay.mailbox
            )))
        );
        complete.send(Delivery::Sent).map_err(|_| "cancelled")?;
        assert_eq!(
            read_json_text(&mut control).await?,
            json!({"jsonrpc":"2.0","id":1,"result":{"authorized":false}})
        );
        let confirm = |device: &str, secret: &str| json!({"jsonrpc":"2.0","method":"confirm_push","id":2,"params":{"device_id":device,"fid":FID,"request_id":request,"challenge":secret}});
        let mut other = relay.prove(&keypair()?, CONTROL, &[]).await?;
        assert_ready(&mut other).await?;
        let valid = confirm(DEVICE, &proof.challenge);
        send_json(&mut other, &valid).await?;
        let denied =
            json!({"jsonrpc":"2.0","id":2,"error":{"code":-32003,"message":"invalid push proof"}});
        assert_eq!(read_json_text(&mut other).await?, denied);
        for wrong in [
            confirm("replacement", &proof.challenge),
            confirm(DEVICE, &request),
        ] {
            send_json(&mut control, &wrong).await?;
            assert_eq!(read_json_text(&mut control).await?, denied);
        }
        send_json(&mut control, &valid).await?;
        let response = read_json_text(&mut control).await?;
        let grant = response
            .pointer("/result/grant")
            .and_then(Value::as_str)
            .ok_or("missing grant")?;
        send_json(&mut control, &valid).await?;
        assert_eq!(read_json_text(&mut control).await?, denied);
        let mut connected = relay.control().await?;
        send_json(&mut connected, &begin(Some(grant))).await?;
        assert_eq!(
            read_json_text(&mut connected).await?,
            json!({"jsonrpc":"2.0","id":1,"result":{"authorized":true}})
        );
        let notify = |credential: &str| json!({"jsonrpc":"2.0","method":"push","id":3,"params":{"device_id":DEVICE,"grant":credential,"kind":"reply","conversation_id":"thread"}});
        send_json(&mut other, &notify(grant)).await?;
        let dead = json!({"jsonrpc":"2.0","id":3,"result":{"status":"dead_token"}});
        assert_eq!(read_json_text(&mut other).await?, dead);
        let mut altered = grant.to_owned().into_bytes();
        let byte = altered.get_mut(10).ok_or("truncated grant")?;
        *byte = if *byte == b'a' { b'b' } else { b'a' };
        send_json(&mut connected, &notify(std::str::from_utf8(&altered)?)).await?;
        assert_eq!(read_json_text(&mut connected).await?, dead);
        assert!(attempts.try_recv().is_err());
        send_json(&mut connected, &notify(grant)).await?;
        let (Push::Notification(message), sent) = next_push(&mut attempts).await? else {
            return Err("expected notification".into());
        };
        assert_eq!(message.fid, FID);
        sent.send(Delivery::Sent).map_err(|_| "cancelled")?;
        assert_eq!(
            read_json_text(&mut connected).await?,
            json!({"jsonrpc":"2.0","id":3,"result":{"status":"sent"}})
        );
        relay.stop().await
    }

    #[tokio::test]
    async fn should_allow_retry_after_failed_challenge_and_reject_the_old_proof()
    -> Result<(), Box<dyn Error>> {
        let (relay, mut attempts) = TestRelay::with_push().await?;
        let mut control = relay.control().await?;
        let request = URL_SAFE_NO_PAD.encode([7; 32]);
        let begin = json!({"jsonrpc":"2.0","method":"begin_push","id":1,"params":{"device_id":DEVICE,"fid":FID,"request_id":request,"grant":null}});
        send_json(&mut control, &begin).await?;
        let (Push::Challenge(first), complete) = next_push(&mut attempts).await? else {
            return Err("expected challenge".into());
        };
        complete.send(Delivery::Failed).map_err(|_| "cancelled")?;
        assert_eq!(
            read_json_text(&mut control).await?.pointer("/error/code"),
            Some(&json!(-32004))
        );
        send_json(&mut control, &begin).await?;
        let (Push::Challenge(second), complete) = next_push(&mut attempts).await? else {
            return Err("expected retry".into());
        };
        assert_ne!(first.challenge, second.challenge);
        complete.send(Delivery::Sent).map_err(|_| "cancelled")?;
        assert_eq!(
            read_json_text(&mut control)
                .await?
                .pointer("/result/authorized"),
            Some(&json!(false))
        );
        let confirm = json!({"jsonrpc":"2.0","method":"confirm_push","id":2,"params":{"device_id":DEVICE,"fid":FID,"request_id":request,"challenge":first.challenge}});
        send_json(&mut control, &confirm).await?;
        assert_eq!(
            read_json_text(&mut control).await?.pointer("/error/code"),
            Some(&json!(-32003))
        );
        relay.stop().await
    }

    #[test]
    fn should_expire_proofs_and_limit_challenges_across_mailboxes() -> Result<(), Box<dyn Error>> {
        use crate::push::authorization::{Action, Enrollment, PushError, Request};
        let (state, _) = single_slot()?;
        let service = state.push.ok_or("missing service")?;
        let now = std::time::Instant::now();
        let enrollment = || {
            Enrollment::new(DEVICE.into(), FID.into(), URL_SAFE_NO_PAD.encode([3; 32]))
                .ok_or("bad enrollment")
        };
        let begin = || {
            Ok::<_, &'static str>(Request::Begin {
                enrollment: enrollment()?,
                grant: None,
            })
        };
        let Ok(Action::Send(Push::Challenge(proof))) = service.prepare(ORIGIN, begin()?, now)
        else {
            return Err("expected proof".into());
        };
        let other = Origin {
            mailbox: "other",
            ..ORIGIN
        };
        assert_eq!(
            service.prepare(other, begin()?, now).err(),
            Some(PushError::Busy)
        );
        let confirm = Request::Confirm {
            enrollment: enrollment()?,
            challenge: proof.challenge,
        };
        assert_eq!(
            service
                .prepare(ORIGIN, confirm, now + Duration::from_secs(60))
                .err(),
            Some(PushError::InvalidProof)
        );
        for seconds in [60, 120] {
            assert!(matches!(
                service.prepare(other, begin()?, now + Duration::from_secs(seconds)),
                Ok(Action::Send(_))
            ));
        }
        assert_eq!(
            service
                .prepare(ORIGIN, begin()?, now + Duration::from_secs(180))
                .err(),
            Some(PushError::Busy)
        );
        assert!(matches!(
            service.prepare(ORIGIN, begin()?, now + Duration::from_secs(3600)),
            Ok(Action::Send(_))
        ));
        Ok(())
    }

    #[tokio::test]
    async fn should_correlate_out_of_order_push_results_without_echoing_tokens()
    -> Result<(), Box<dyn Error>> {
        let (relay, mut attempts) = TestRelay::with_push().await?;
        let mut control = relay.control().await?;
        let preview = "AQIDBAUGBwgJCgsMDQ4PEBESExQVFhcYGRobHB0";
        let request = json!({
            "jsonrpc": "2.0", "id": "old-device", "method": "push",
            "params": {
                "grant":test_grant(&relay.mailbox,DEVICE,FID)?, "device_id": DEVICE, "conversation_id": "thread-12",
                "kind": "approval_timeout", "preview": preview
            }
        });
        send_json(&mut control, &request).await?;
        let (push, old) = next_push(&mut attempts).await?;
        let pairing = URL_SAFE_NO_PAD.encode(Sha256::digest(format!(
            "apollo-pairing-v1\n{}\n{DEVICE}",
            relay.mailbox
        )));
        assert_eq!(
            push,
            Push::Notification(Notification {
                fid: FID.into(),
                pairing: pairing.clone(),
                conversation_id: "thread-12".into(),
                kind: Kind::ApprovalTimeout,
                message_id: None,
                preview: Some(preview.into())
            })
        );
        send_json(&mut control, &push_request(19, &relay.mailbox)?).await?;
        let (push, current) = next_push(&mut attempts).await?;
        assert_eq!(
            push,
            Push::Notification(Notification {
                fid: "c000000000000000000019".into(),
                pairing,
                conversation_id: "thread-41".into(),
                kind: Kind::Reply,
                message_id: None,
                preview: None
            })
        );

        current
            .send(Delivery::Sent)
            .map_err(|_| "current push cancelled")?;
        assert_eq!(
            read_json_text(&mut control).await?,
            json!({
                "jsonrpc": "2.0", "id": 19, "result": {"status": "sent"}
            })
        );
        old.send(Delivery::DeadToken)
            .map_err(|_| "old push cancelled")?;
        assert_eq!(
            read_json_text(&mut control).await?,
            json!({
                "jsonrpc": "2.0", "id": "old-device", "result": {"status": "dead_token"}
            })
        );
        relay.stop().await
    }

    #[tokio::test]
    async fn should_bind_numbered_alerts_and_reads_to_the_authorized_installation()
    -> Result<(), Box<dyn Error>> {
        let (relay, mut attempts) = TestRelay::with_push().await?;
        let mut control = relay.control().await?;
        let grant = test_grant(&relay.mailbox, DEVICE, FID)?;
        let pairing = URL_SAFE_NO_PAD.encode(Sha256::digest(format!(
            "apollo-pairing-v1\n{}\n{DEVICE}",
            relay.mailbox
        )));
        for (destination, name, kind) in [
            ("thread", "reply", Kind::Reply),
            ("thread", "read", Kind::Read),
            ("inbox", "inbox", Kind::Inbox),
            ("inbox", "read", Kind::Read),
        ] {
            let request = json!({
                "jsonrpc": "2.0", "id": name, "method": "push",
                "params": {
                    "grant": grant, "device_id": DEVICE, "conversation_id": destination,
                    "kind": name, "message_id": i64::MAX
                }
            });
            send_json(&mut control, &request).await?;
            let (push, complete) = next_push(&mut attempts).await?;
            assert_eq!(
                push,
                Push::Notification(Notification {
                    fid: FID.into(),
                    pairing: pairing.clone(),
                    conversation_id: destination.into(),
                    kind,
                    message_id: Some(i64::MAX),
                    preview: None,
                })
            );
            complete.send(Delivery::Sent).map_err(|_| "cancelled")?;
            assert_eq!(
                read_json_text(&mut control).await?,
                json!({"jsonrpc":"2.0", "id":name, "result":{"status":"sent"}})
            );
        }
        relay.stop().await
    }

    #[tokio::test]
    async fn should_answer_ping_and_forward_app_connect_while_a_push_is_pending()
    -> Result<(), Box<dyn Error>> {
        let (relay, mut attempts) = TestRelay::with_push().await?;
        let mut control = relay.control().await?;
        send_json(&mut control, &push_request(21, &relay.mailbox)?).await?;
        let (_, complete) = next_push(&mut attempts).await?;

        send_json(
            &mut control,
            &json!({"jsonrpc":"2.0", "id":22, "method":"ping"}),
        )
        .await?;
        assert_eq!(
            read_json_text(&mut control).await?,
            json!({
                "jsonrpc":"2.0", "id":22, "result":{"ok":true}
            })
        );
        let _app = relay.app(PHONE).await?;
        let notification = read_json_text(&mut control).await?;
        assert_eq!(notification.get("method"), Some(&json!("app_connect")));
        complete
            .send(Delivery::Failed)
            .map_err(|_| "push cancelled")?;
        assert_eq!(
            read_json_text(&mut control).await?,
            json!({
                "jsonrpc":"2.0", "id":21, "result":{"status":"failed"}
            })
        );
        relay.stop().await
    }

    #[tokio::test]
    async fn should_ignore_push_notifications_and_reject_invalid_requests_without_dispatch()
    -> Result<(), Box<dyn Error>> {
        let (relay, mut attempts) = TestRelay::with_push().await?;
        let mut control = relay.control().await?;
        send_json(
            &mut control,
            &json!({
                "jsonrpc":"2.0", "method":"push",
                "params":{"token":"private", "conversation_id":"inbox", "kind":"inbox"}
            }),
        )
        .await?;
        let expected = json!({
            "jsonrpc":"2.0", "id":31, "error":{"code":-32602, "message":"invalid params"}
        });
        for params in [
            Value::Null,
            json!(["private", "thread", "reply", null]),
            json!({"conversation_id":"thread", "kind":"reply"}),
            json!({"token":"private", "conversation_id":"thread", "kind":"reply"}),
            json!({"grant":"private","device_id":DEVICE,"token":"private", "conversation_id":"thread", "kind":"reply"}),
            json!({"grant":"private","device_id":DEVICE,"conversation_id":"thread", "kind":{"reply":null}}),
            json!({"grant":"private","device_id":DEVICE,"conversation_id":"thread", "kind":"read"}),
            json!({"grant":"private","device_id":DEVICE,"conversation_id":"thread", "kind":"read","message_id":0}),
            json!({"grant":"private","device_id":DEVICE,"conversation_id":"thread", "kind":"read","message_id":"43"}),
            json!({"grant":"private","device_id":DEVICE,"conversation_id":"thread", "kind":"read","message_id":43,"preview":"AQIDBAUGBwgJCgsMDQ4PEBESExQVFhcYGRobHB0"}),
            json!({"grant":"private","device_id":DEVICE,"conversation_id":"thread", "kind":"reply","message_id":-1}),
            json!({"grant":"private","device_id":DEVICE,"conversation_id":"thread", "kind":"waiting","message_id":43}),
            json!({"token":"private", "conversation_id":"thread", "kind":"Reply"}),
            json!({"token":"private", "conversation_id":"thread", "kind":"inbox"}),
            json!({"token":"private", "conversation_id":"thread", "kind":"reply", "extra":"hidden"}),
            json!({"token":"private", "conversation_id":"thread", "kind":"reply", "preview":42}),
            json!({"token":"private", "conversation_id":"thread", "kind":"reply", "preview":"plain text"}),
        ] {
            send_json(
                &mut control,
                &json!({
                    "jsonrpc":"2.0", "id":31, "method":"push", "params":params
                }),
            )
            .await?;
            assert_eq!(read_json_text(&mut control).await?, expected);
        }
        assert!(attempts.try_recv().is_err());
        relay.stop().await
    }

    #[tokio::test]
    async fn should_report_push_disabled_when_no_sender_is_configured() -> Result<(), Box<dyn Error>>
    {
        let relay = TestRelay::start(MailboxConfig::default()).await?;
        let mut control = relay.control().await?;
        send_json(&mut control, &push_request(44, &relay.mailbox)?).await?;
        assert_eq!(
            read_json_text(&mut control).await?,
            json!({
                "jsonrpc":"2.0", "id":44, "error":{"code":-32001, "message":"push disabled"}
            })
        );
        relay.stop().await
    }

    fn stalled_writer(
        started: oneshot::Sender<()>,
    ) -> impl futures_util::Sink<axum::extract::ws::Message> + Unpin {
        Box::pin(futures_util::sink::unfold(
            started,
            |started, _| async move {
                let _ = started.send(());
                std::future::pending::<Result<oneshot::Sender<()>, ()>>().await
            },
        ))
    }

    fn single_slot() -> Result<(super::ControlState, PushAttempts), &'static str> {
        let (sender, attempts) = mpsc::unbounded_channel();
        let control = super::ControlState {
            registry: Arc::new(MailboxRegistry::new(
                MailboxConfig::default(),
                Arc::new(RandomSessionIdGenerator),
            )),
            push: Some(PushService::for_test(Arc::new(TestPushSender(sender)))?),
            push_slots: tokio::sync::Semaphore::new(1),
            started: tokio::time::Instant::now(),
            activity: super::Activity::default(),
        };
        Ok((control, attempts))
    }

    fn request_stream(
        requests: Vec<Value>,
    ) -> impl futures_util::Stream<Item = Result<axum::extract::ws::Message, ()>> + Unpin {
        futures_util::stream::iter(
            requests
                .into_iter()
                .map(|request| Ok(axum::extract::ws::Message::Text(request.to_string().into()))),
        )
        .chain(futures_util::stream::pending())
    }

    #[tokio::test(start_paused = true)]
    async fn should_allow_a_healthy_mailbox_to_deliver_before_a_stalled_write_times_out()
    -> Result<(), Box<dyn Error>> {
        let (control, mut attempts) = single_slot()?;
        let (_commands, command_rx) = mpsc::channel(1);
        let (started, writing) = oneshot::channel();
        let mailbox = tokio::sync::Semaphore::new(1);
        let reader = request_stream(vec![
            push_request(1, ORIGIN.mailbox)?,
            json!({"jsonrpc":"2.0","method":"ping","id":2}),
        ]);
        let origin_mailbox = origin_mailbox()?;
        let stalled = super::drive_control(
            reader,
            stalled_writer(started),
            command_rx,
            &control,
            &origin_mailbox,
            ORIGIN.source,
            &mailbox,
        );
        let healthy = async {
            writing.await?;
            let (_, complete) = next_push(&mut attempts).await?;
            complete
                .send(Delivery::Sent)
                .map_err(|_| "first cancelled")?;
            let released = control.push_slots.acquire().await?;
            drop(released);
            let other = tokio::sync::Semaphore::new(1);
            let other_origin = Origin {
                mailbox: "other",
                ..ORIGIN
            };
            let (id, request) = push_action(3, other_origin.mailbox)?;
            let super::ControlReply::Pending(delivery) =
                control.dispatch(id, request, other_origin, &other)
            else {
                return Err("healthy mailbox busy".into());
            };
            let finish = async {
                let (_, complete) = next_push(&mut attempts).await?;
                complete
                    .send(Delivery::Sent)
                    .map_err(|_| "second cancelled")?;
                Ok::<_, Box<dyn Error>>(())
            };
            let (reply, result) = tokio::join!(delivery, finish);
            result?;
            assert_eq!(
                serde_json::from_str::<Value>(&reply.ok_or("missing reply")?)?,
                json!({"jsonrpc":"2.0", "id":3, "result":{"status":"sent"}})
            );
            Ok::<_, Box<dyn Error>>(())
        };
        tokio::pin!(stalled);
        tokio::select! {
            outcome = healthy => outcome?,
            end = &mut stalled => return Err(format!("writer ended before capacity recovered: {end:?}").into()),
        }
        assert_eq!(
            tokio::time::timeout(super::WRITE_TIMEOUT + Duration::from_secs(1), stalled).await?,
            None
        );
        Ok(())
    }

    #[tokio::test(start_paused = true)]
    async fn should_disconnect_when_the_control_reply_queue_fills() -> Result<(), &'static str> {
        let (control, _attempts) = single_slot()?;
        let (_commands, command_rx) = mpsc::channel(1);
        let (started, _writing) = oneshot::channel();
        let mailbox = tokio::sync::Semaphore::new(1);
        let ping = json!({"jsonrpc":"2.0","method":"ping","id":1});
        let reader = request_stream(vec![ping; super::CONTROL_QUEUE_CAPACITY + 2]);
        let reason = super::drive_control(
            reader,
            stalled_writer(started),
            command_rx,
            &control,
            &origin_mailbox()?,
            ORIGIN.source,
            &mailbox,
        )
        .await;
        assert_eq!(reason, Some(super::RelayClose::ControlBackpressure));
        Ok(())
    }

    #[tokio::test(start_paused = true)]
    async fn should_release_both_limits_when_delivery_exceeds_its_budget()
    -> Result<(), Box<dyn Error>> {
        let (control, mut attempts) = single_slot()?;
        let mailbox = tokio::sync::Semaphore::new(1);
        let (id, request) = push_action(1, ORIGIN.mailbox)?;
        let super::ControlReply::Pending(delivery) =
            control.dispatch(id, request, ORIGIN, &mailbox)
        else {
            return Err("capacity unavailable".into());
        };
        let reply = tokio::time::timeout(super::DELIVERY_BUDGET + Duration::from_secs(1), delivery)
            .await?
            .ok_or("missing response")?;
        assert_eq!(
            serde_json::from_str::<Value>(&reply)?,
            json!({"jsonrpc":"2.0","id":1,"result":{"status":"failed"}})
        );
        assert!(attempts.try_recv()?.1.is_closed());
        assert_eq!(
            (
                mailbox.available_permits(),
                control.push_slots.available_permits()
            ),
            (1, 1)
        );
        Ok(())
    }
    async fn occupy_slots(
        control: &mut ClientWs,
        attempts: &mut PushAttempts,
        count: usize,
        mailbox: &str,
    ) -> Result<Vec<oneshot::Sender<Delivery>>, Box<dyn Error>> {
        let mut pending = Vec::with_capacity(count);
        for id in 0..count {
            send_json(control, &push_request(id, mailbox)?).await?;
            pending.push(next_push(attempts).await?.1);
        }
        Ok(pending)
    }

    async fn assert_push_busy(control: &mut ClientWs, mailbox: &str) -> Result<(), Box<dyn Error>> {
        send_json(control, &push_request(999, mailbox)?).await?;
        assert_eq!(
            read_json_text(control).await?,
            json!({
                "jsonrpc":"2.0", "id":999, "error":{"code":-32002, "message":"push busy"}
            })
        );
        Ok(())
    }

    #[tokio::test]
    async fn should_limit_pushes_per_socket_and_cancel_them_on_replacement()
    -> Result<(), Box<dyn Error>> {
        let (relay, mut attempts) = TestRelay::with_push().await?;
        let mut control = relay.control().await?;
        let pending = occupy_slots(
            &mut control,
            &mut attempts,
            MAX_PUSHES_PER_MAILBOX,
            &relay.mailbox,
        )
        .await?;
        assert_push_busy(&mut control, &relay.mailbox).await?;

        let _replacement = relay.control().await?;
        assert_eq!(
            read_close_code(&mut control).await?,
            CLOSE_CODE_PLUGIN_REPLACED
        );
        for mut completion in pending {
            tokio::time::timeout(TEST_TIMEOUT, completion.closed()).await?;
        }
        relay.stop().await
    }

    #[tokio::test]
    async fn should_share_push_capacity_across_mailboxes_and_release_it_on_disconnect()
    -> Result<(), Box<dyn Error>> {
        let (relay, mut attempts) = TestRelay::with_push().await?;
        let mut sockets = Vec::new();
        let mut pending = Vec::new();
        while pending.len() < MAX_CONCURRENT_PUSHES {
            let keys = keypair()?;
            let mailbox = URL_SAFE_NO_PAD.encode(
                Sha256::new()
                    .chain_update(b"apollo-mailbox-v1:")
                    .chain_update(&keys.public)
                    .finalize(),
            );
            let mut ws = relay.prove(&keys, CONTROL, &[]).await?;
            assert_ready(&mut ws).await?;
            let count = (MAX_CONCURRENT_PUSHES - pending.len()).min(MAX_PUSHES_PER_MAILBOX);
            pending.extend(occupy_slots(&mut ws, &mut attempts, count, &mailbox).await?);
            sockets.push(ws);
        }
        let mut control = relay.control().await?;
        assert_push_busy(&mut control, &relay.mailbox).await?;

        sockets
            .pop()
            .ok_or("missing busy socket")?
            .close(None)
            .await?;
        let mut completion = pending.pop().ok_or("missing pending push")?;
        tokio::time::timeout(TEST_TIMEOUT, completion.closed()).await?;
        send_json(&mut control, &push_request(80, &relay.mailbox)?).await?;
        let (_, complete) = next_push(&mut attempts).await?;
        complete
            .send(Delivery::Sent)
            .map_err(|_| "push cancelled")?;
        assert_eq!(
            read_json_text(&mut control).await?,
            json!({
                "jsonrpc":"2.0", "id":80, "result":{"status":"sent"}
            })
        );
        relay.stop().await
    }

    #[tokio::test]
    async fn should_keep_control_and_pending_app_when_proof_is_missing_invalid_or_replayed()
    -> Result<(), Box<dyn Error>> {
        let relay = TestRelay::start(MailboxConfig::default()).await?;
        let (mut control, challenge) = relay.challenge(&relay.keys, CONTROL).await?;
        let response = ClientMessage::binary(proof(&relay.keys, CONTROL, &challenge, &[])?);
        control.send(response.clone()).await?;
        assert_ready(&mut control).await?;
        let mut app = relay.app(PHONE).await?;
        let session = next_session(&mut control).await?;

        let (mut unproven, _) = relay.challenge(&relay.keys, CONTROL).await?;
        let _another_app = relay.app(PHONE).await?;
        assert_ne!(next_session(&mut control).await?, session);
        send_json(&mut unproven, &push_request(1, &relay.mailbox)?).await?;
        assert_eq!(
            read_close_code(&mut unproven).await?,
            CLOSE_CODE_AUTHENTICATION_FAILED
        );

        let (mut stale_socket, _) = relay.challenge(&relay.keys, CONTROL).await?;
        stale_socket.send(response).await?;
        assert_eq!(
            read_close_code(&mut stale_socket).await?,
            CLOSE_CODE_AUTHENTICATION_FAILED
        );

        let mut invalid = relay
            .prove(&relay.keys, CONTROL, session.as_bytes())
            .await?;
        assert_eq!(
            read_close_code(&mut invalid).await?,
            CLOSE_CODE_AUTHENTICATION_FAILED
        );

        let mut data = relay.data(&session).await?;
        let frame = ClientMessage::binary(b"pending".as_slice());
        app.send(frame.clone()).await?;
        assert_eq!(next_message(&mut data).await?, frame);
        let _new_app = relay.app(PHONE).await?;
        assert_ne!(next_session(&mut control).await?, session);
        relay.stop().await
    }

    #[tokio::test]
    async fn should_bind_data_ticket_to_one_attachment_by_its_mailbox_key()
    -> Result<(), Box<dyn Error>> {
        let relay = TestRelay::start(MailboxConfig::default()).await?;
        let mut control = relay.control().await?;
        let mut app = relay.app(PHONE).await?;
        let session = next_session(&mut control).await?;

        let mut wrong_key = relay.prove(&keypair()?, DATA, session.as_bytes()).await?;
        assert_eq!(
            read_close_code(&mut wrong_key).await?,
            CLOSE_CODE_SESSION_NOT_FOUND
        );
        let mut data = relay.data(&session).await?;
        let mut reused = relay.prove(&relay.keys, DATA, session.as_bytes()).await?;
        assert_eq!(
            read_close_code(&mut reused).await?,
            CLOSE_CODE_SESSION_NOT_FOUND
        );

        let frame = ClientMessage::binary(b"original".as_slice());
        data.send(frame.clone()).await?;
        assert_eq!(next_message(&mut app).await?, frame);
        relay.stop().await
    }

    #[tokio::test]
    async fn should_keep_a_ticket_pending_when_the_data_proof_is_corrupted()
    -> Result<(), Box<dyn Error>> {
        let relay = TestRelay::start(MailboxConfig::default()).await?;
        let mut control = relay.control().await?;
        let _app = relay.app(PHONE).await?;
        let session = next_session(&mut control).await?;
        let (mut invalid, challenge) = relay.challenge(&relay.keys, DATA).await?;
        let mut response = proof(&relay.keys, DATA, &challenge, session.as_bytes())?;
        *response.last_mut().ok_or("empty proof")? ^= 1;
        invalid.send(ClientMessage::binary(response)).await?;
        assert_eq!(
            read_close_code(&mut invalid).await?,
            CLOSE_CODE_AUTHENTICATION_FAILED
        );

        let _data = relay.data(&session).await?;
        relay.stop().await
    }

    #[tokio::test]
    async fn should_bind_challenges_to_the_socket_role() -> Result<(), Box<dyn Error>> {
        let relay = TestRelay::start(MailboxConfig::default()).await?;
        for (role, wrong_role) in [(CONTROL, DATA), (DATA, CONTROL)] {
            let (mut ws, challenge) = relay.challenge(&relay.keys, role).await?;
            assert_eq!(
                proof(&relay.keys, wrong_role, &challenge, &[]),
                Err(snow::Error::Decrypt)
            );
            ws.close(None).await?;
        }
        relay.stop().await
    }

    #[tokio::test]
    async fn should_count_both_bridged_sockets_until_disconnect_and_release_their_capacity()
    -> Result<(), Box<dyn Error>> {
        let limits = crate::admission::Limits::from_env(|key| {
            (key == "RELAY_MAX_WEBSOCKETS").then(|| "3".to_owned())
        })?;
        let relay = TestRelay::start_with_limits(MailboxConfig::default(), None, limits).await?;
        let mut control = relay.control().await?;
        let mut app = relay.app(PHONE).await?;
        let ticket = next_session(&mut control).await?;
        let mut peer = relay.data(&ticket).await?;
        let request = relay.app_request(&format!("{}{PHONE}", relay.mailbox), HANDSHAKE)?;
        let Err(WsError::Http(response)) = connect_async(request).await else {
            return Err("expected refusal before upgrade".into());
        };
        assert!(matches!(response.status().as_u16(), 429 | 503));
        app.close(None).await?;
        assert!(matches!(
            next_message(&mut peer).await?,
            ClientMessage::Close(_)
        ));
        let mut next = relay.app(PHONE).await?;
        let ticket = next_session(&mut control).await?;
        let mut next_peer = relay.data(&ticket).await?;
        let frame = ClientMessage::binary(b"recovered".as_slice());
        next.send(frame.clone()).await?;
        assert_eq!(next_message(&mut next_peer).await?, frame);
        relay.stop().await
    }

    #[tokio::test]
    async fn should_reject_invalid_public_key_frames_before_challenging()
    -> Result<(), Box<dyn Error>> {
        let relay = TestRelay::start(MailboxConfig::default()).await?;
        for frame in [
            ClientMessage::Text(relay.mailbox.clone().into()),
            ClientMessage::binary(vec![1; 31]),
            ClientMessage::binary(vec![1; 33]),
            ClientMessage::binary(vec![0; 32]),
        ] {
            let (mut ws, _) = connect_async(relay.ws_url("/v2/plugin/control")).await?;
            ws.send(frame).await?;
            assert_eq!(
                read_close_code(&mut ws).await?,
                CLOSE_CODE_AUTHENTICATION_FAILED
            );
        }
        relay.stop().await
    }

    #[tokio::test]
    async fn should_refuse_legacy_routes_before_upgrade() -> Result<(), Box<dyn Error>> {
        let relay = TestRelay::start(MailboxConfig::default()).await?;
        for path in [
            "/v1/plugin/control/mailbox",
            "/v1/plugin/data/mailbox/session",
            "/v1/app/mailbox?device_id=phone-1",
        ] {
            let Err(WsError::Http(response)) = connect_async(relay.ws_url(path)).await else {
                return Err(format!("expected HTTP rejection for {path}").into());
            };
            assert_eq!(response.status().as_u16(), 404);
        }
        relay.stop().await
    }

    #[tokio::test]
    async fn should_reject_invalid_identifiers_with_http_400_before_upgrade()
    -> Result<(), Box<dyn Error>> {
        let relay = TestRelay::start(MailboxConfig::default()).await?;

        for path in [
            "bad.mailbox?device_id=phone-1",
            "good-mailbox?device_id=bad%20id",
            "good-mailbox?challenge_id=bad%20id",
        ] {
            let request = relay.app_request(path, HANDSHAKE)?;
            let Err(WsError::Http(response)) = connect_async(request).await else {
                return Err(format!("expected HTTP 400 for {path}").into());
            };
            assert_eq!(
                response.status().as_u16(),
                400,
                "unexpected status for {path}"
            );
        }

        relay.stop().await?;
        Ok(())
    }

    #[tokio::test]
    async fn should_require_exactly_one_app_identity_before_upgrade() -> Result<(), Box<dyn Error>>
    {
        let relay = TestRelay::start(MailboxConfig::default()).await?;
        let _control = relay.control().await?;

        for query in [
            "",
            "?device_id=",
            "?device_id=phone-1&challenge_id=code-1",
            "?device=phone-1",
        ] {
            let request = relay.app_request(&format!("{}{query}", relay.mailbox), HANDSHAKE)?;
            let Err(WsError::Http(response)) = connect_async(request).await else {
                return Err(format!("expected HTTP 400 for '{query}'").into());
            };
            assert_eq!(
                response.status().as_u16(),
                400,
                "unexpected status for '{query}'"
            );
        }

        relay.stop().await?;
        Ok(())
    }
}
