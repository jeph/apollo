use std::ops::ControlFlow;
use std::sync::Arc;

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
use axum::http::StatusCode;
use axum::response::IntoResponse;
use axum::response::Response;
use axum::routing::get;
use futures_util::SinkExt;
use futures_util::StreamExt;
use futures_util::stream::SplitSink;
use futures_util::stream::SplitStream;
use serde::Deserialize;
use serde::Serialize;

use crate::mailbox::control_rpc;
use crate::mailbox::domain::AppSessionError;
use crate::mailbox::domain::DeviceId;
use crate::mailbox::domain::MailboxConfig;
use crate::mailbox::domain::MailboxId;
use crate::mailbox::domain::MailboxRegistry;
use crate::mailbox::domain::PendingAppSession;
use crate::mailbox::domain::PendingSessionFailure;
use crate::mailbox::domain::SessionAttachError;
use crate::mailbox::domain::SessionId;

pub const CLOSE_CODE_UNSUPPORTED_DATA: u16 = 1003;
pub const CLOSE_CODE_MESSAGE_TOO_BIG: u16 = 1009;
pub const CLOSE_CODE_PLUGIN_OFFLINE: u16 = 4404;
pub const CLOSE_CODE_PLUGIN_CONNECT_TIMEOUT: u16 = 4408;
pub const CLOSE_CODE_PLUGIN_REPLACED: u16 = 4409;
pub const CLOSE_CODE_SESSION_NOT_FOUND: u16 = 4410;
pub const CLOSE_CODE_TOO_MANY_PENDING_SESSIONS: u16 = 4413;

#[derive(Debug, Deserialize)]
struct AppConnectQuery {
    device_id: Option<String>,
}

#[derive(Debug, Serialize)]
struct ErrorResponseDto {
    error: String,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum RelayClose {
    UnsupportedDataFrame,
    UnsupportedControlFrame,
    EarlyBufferExceeded,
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
            Self::EarlyBufferExceeded => CLOSE_CODE_MESSAGE_TOO_BIG,
            Self::PluginOffline => CLOSE_CODE_PLUGIN_OFFLINE,
            Self::PluginConnectTimeout => CLOSE_CODE_PLUGIN_CONNECT_TIMEOUT,
            Self::PluginReplaced => CLOSE_CODE_PLUGIN_REPLACED,
            Self::SessionNotFound => CLOSE_CODE_SESSION_NOT_FOUND,
            Self::TooManyPendingSessions => CLOSE_CODE_TOO_MANY_PENDING_SESSIONS,
        }
    }

    const fn reason(self) -> &'static str {
        match self {
            Self::UnsupportedDataFrame => "only binary frames are supported",
            Self::UnsupportedControlFrame => "control channel accepts text JSON-RPC frames only",
            Self::EarlyBufferExceeded => "early message buffer exceeded",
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
    Paired {
        plugin_socket: Box<WebSocket>,
        early_frames: Vec<Bytes>,
    },
    CloseApp(RelayClose),
    AppDisconnected,
}

#[derive(Debug, Default)]
struct EarlyFrameBuffer {
    frames: Vec<Bytes>,
    total_bytes: usize,
}

impl EarlyFrameBuffer {
    fn try_push(&mut self, payload: Bytes, config: MailboxConfig) -> Result<(), RelayClose> {
        let next_bytes = self.total_bytes.saturating_add(payload.len());
        if self.frames.len() >= config.max_early_app_frames
            || next_bytes > config.max_early_app_bytes
        {
            return Err(RelayClose::EarlyBufferExceeded);
        }
        self.total_bytes = next_bytes;
        self.frames.push(payload);
        Ok(())
    }

    fn into_frames(self) -> Vec<Bytes> {
        self.frames
    }
}

#[derive(Debug)]
enum DirectionEnd {
    PeerClosed(Option<CloseFrame>),
    UnsupportedTextFrame,
    TransportEnded,
}

pub fn router(registry: Arc<MailboxRegistry<WebSocket>>) -> Router {
    Router::new()
        .route(
            "/v1/plugin/control/{mailbox_id}",
            get(upgrade_plugin_control),
        )
        .route(
            "/v1/plugin/data/{mailbox_id}/{session_id}",
            get(upgrade_plugin_data),
        )
        .route("/v1/app/{mailbox_id}", get(upgrade_app_data))
        .with_state(registry)
}

async fn upgrade_plugin_control(
    ws: WebSocketUpgrade,
    Path(raw_mailbox_id): Path<String>,
    State(registry): State<Arc<MailboxRegistry<WebSocket>>>,
) -> Response {
    let mailbox_id = match MailboxId::new(raw_mailbox_id) {
        Ok(id) => id,
        Err(error) => return bad_request_response(&error.to_string()),
    };
    let max_bytes = registry.config().max_control_message_bytes;

    ws.max_message_size(max_bytes)
        .max_frame_size(max_bytes)
        .on_upgrade(move |socket| handle_plugin_control(socket, mailbox_id, registry))
}

async fn upgrade_plugin_data(
    ws: WebSocketUpgrade,
    Path((raw_mailbox_id, raw_session_id)): Path<(String, String)>,
    State(registry): State<Arc<MailboxRegistry<WebSocket>>>,
) -> Response {
    let mailbox_id = match MailboxId::new(raw_mailbox_id) {
        Ok(id) => id,
        Err(error) => return bad_request_response(&error.to_string()),
    };
    let session_id = match SessionId::new(raw_session_id) {
        Ok(id) => id,
        Err(error) => return bad_request_response(&error.to_string()),
    };
    let max_bytes = registry.config().max_data_message_bytes;

    ws.max_message_size(max_bytes)
        .max_frame_size(max_bytes)
        .on_upgrade(move |socket| handle_plugin_data(socket, mailbox_id, session_id, registry))
}

async fn upgrade_app_data(
    ws: WebSocketUpgrade,
    Path(raw_mailbox_id): Path<String>,
    Query(query): Query<AppConnectQuery>,
    State(registry): State<Arc<MailboxRegistry<WebSocket>>>,
) -> Response {
    let mailbox_id = match MailboxId::new(raw_mailbox_id) {
        Ok(id) => id,
        Err(error) => return bad_request_response(&error.to_string()),
    };
    let device_id = match query.device_id.map(DeviceId::new).transpose() {
        Ok(id) => id,
        Err(error) => return bad_request_response(&error.to_string()),
    };
    let max_bytes = registry.config().max_data_message_bytes;

    ws.max_message_size(max_bytes)
        .max_frame_size(max_bytes)
        .on_upgrade(move |socket| handle_app_data(socket, mailbox_id, device_id, registry))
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
    registry: Arc<MailboxRegistry<WebSocket>>,
) {
    let registration = registry.register_plugin(mailbox_id.clone()).await;
    let registration_id = registration.registration_id;
    let mut commands = registration.commands;
    let mut replaced = registration.replaced;

    tracing::info!(
        mailbox_id = %mailbox_id,
        registration_id = registration_id.as_u64(),
        "plugin control websocket registered"
    );

    loop {
        tokio::select! {
            biased;
            _ = &mut replaced => {
                tracing::info!(
                    mailbox_id = %mailbox_id,
                    registration_id = registration_id.as_u64(),
                    "plugin control websocket replaced by newer connection"
                );
                close_socket(&mut socket, RelayClose::PluginReplaced).await;
                break;
            }
            maybe_command = commands.recv() => {
                let Some(command) = maybe_command else {
                    break;
                };
                let Ok(payload) = control_rpc::encode_control_command(&command) else {
                    tracing::error!(mailbox_id = %mailbox_id, "failed to serialize control command");
                    continue;
                };
                if socket.send(Message::Text(Utf8Bytes::from(payload))).await.is_err() {
                    break;
                }
            }
            maybe_message = socket.recv() => {
                if handle_control_frame(&mut socket, maybe_message).await.is_break() {
                    break;
                }
            }
        }
    }

    registry
        .unregister_plugin(&mailbox_id, registration_id)
        .await;
    tracing::info!(
        mailbox_id = %mailbox_id,
        registration_id = registration_id.as_u64(),
        "plugin control websocket unregistered"
    );
}

async fn handle_control_frame(
    socket: &mut WebSocket,
    maybe_message: Option<Result<Message, axum::Error>>,
) -> ControlFlow<()> {
    match maybe_message {
        Some(Ok(Message::Text(text))) => {
            let Some(reply) = control_rpc::handle_incoming_message(&text) else {
                return ControlFlow::Continue(());
            };
            if socket
                .send(Message::Text(Utf8Bytes::from(reply)))
                .await
                .is_err()
            {
                return ControlFlow::Break(());
            }
            ControlFlow::Continue(())
        }
        Some(Ok(Message::Binary(_))) => {
            close_socket(socket, RelayClose::UnsupportedControlFrame).await;
            ControlFlow::Break(())
        }
        Some(Ok(Message::Ping(_) | Message::Pong(_))) => ControlFlow::Continue(()),
        Some(Ok(Message::Close(_)) | Err(_)) | None => ControlFlow::Break(()),
    }
}

async fn handle_plugin_data(
    socket: WebSocket,
    mailbox_id: MailboxId,
    session_id: SessionId,
    registry: Arc<MailboxRegistry<WebSocket>>,
) {
    match registry
        .attach_plugin_data(&mailbox_id, &session_id, socket)
        .await
    {
        Ok(()) => {
            tracing::debug!(
                mailbox_id = %mailbox_id,
                session_id = %session_id,
                "plugin data websocket attached to pending app session"
            );
        }
        Err((SessionAttachError::SessionNotFound, mut returned_socket)) => {
            tracing::debug!(
                mailbox_id = %mailbox_id,
                session_id = %session_id,
                "plugin data websocket rejected: session not found"
            );
            close_socket(&mut returned_socket, RelayClose::SessionNotFound).await;
        }
    }
}

async fn handle_app_data(
    mut app_socket: WebSocket,
    mailbox_id: MailboxId,
    device_id: Option<DeviceId>,
    registry: Arc<MailboxRegistry<WebSocket>>,
) {
    let pending = match registry
        .request_app_session(&mailbox_id, device_id.clone())
        .await
    {
        Ok(pending) => pending,
        Err(AppSessionError::PluginOffline) => {
            tracing::debug!(mailbox_id = %mailbox_id, "app rejected: plugin offline");
            close_socket(&mut app_socket, RelayClose::PluginOffline).await;
            return;
        }
        Err(AppSessionError::TooManyPendingSessions) => {
            tracing::warn!(
                mailbox_id = %mailbox_id,
                "app rejected: too many pending sessions"
            );
            close_socket(&mut app_socket, RelayClose::TooManyPendingSessions).await;
            return;
        }
    };

    let session_id = pending.session_id.clone();
    tracing::debug!(
        mailbox_id = %mailbox_id,
        session_id = %session_id,
        device_id = device_id.as_ref().map(DeviceId::as_str),
        "app session waiting for plugin data websocket"
    );

    let outcome = wait_for_plugin_peer(&mut app_socket, pending, registry.config()).await;
    let (mut plugin_socket, early_frames) = match outcome {
        RendezvousOutcome::Paired {
            plugin_socket,
            early_frames,
        } => (*plugin_socket, early_frames),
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

    for frame in early_frames {
        if plugin_socket.send(Message::Binary(frame)).await.is_err() {
            let _ = app_socket.send(Message::Close(None)).await;
            return;
        }
    }

    bridge_binary_sockets(app_socket, plugin_socket).await;
}

async fn wait_for_plugin_peer(
    app_socket: &mut WebSocket,
    pending: PendingAppSession<WebSocket>,
    config: MailboxConfig,
) -> RendezvousOutcome {
    let mut peer_rx = pending.peer_rx;
    let timeout = tokio::time::sleep(config.connect_timeout);
    tokio::pin!(timeout);

    let mut early_buffer = EarlyFrameBuffer::default();

    loop {
        tokio::select! {
            biased;
            peer_result = &mut peer_rx => {
                return match peer_result {
                    Ok(Ok(plugin_socket)) => RendezvousOutcome::Paired {
                        plugin_socket: Box::new(plugin_socket),
                        early_frames: early_buffer.into_frames(),
                    },
                    Ok(Err(PendingSessionFailure::PluginOffline)) | Err(_) => {
                        RendezvousOutcome::CloseApp(RelayClose::PluginOffline)
                    }
                };
            }
            () = &mut timeout => {
                return RendezvousOutcome::CloseApp(RelayClose::PluginConnectTimeout);
            }
            maybe_message = app_socket.recv() => {
                match maybe_message {
                    Some(Ok(Message::Binary(payload))) => {
                        if let Err(close_reason) = early_buffer.try_push(payload, config) {
                            return RendezvousOutcome::CloseApp(close_reason);
                        }
                    }
                    Some(Ok(Message::Text(_))) => {
                        return RendezvousOutcome::CloseApp(RelayClose::UnsupportedDataFrame);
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

async fn bridge_binary_sockets(app_socket: WebSocket, plugin_socket: WebSocket) {
    enum EndedSide {
        App(DirectionEnd),
        Plugin(DirectionEnd),
    }

    let (mut app_tx, mut app_rx) = app_socket.split();
    let (mut plugin_tx, mut plugin_rx) = plugin_socket.split();

    let ended = tokio::select! {
        end = forward_binary_direction(&mut app_rx, &mut plugin_tx) => EndedSide::App(end),
        end = forward_binary_direction(&mut plugin_rx, &mut app_tx) => EndedSide::Plugin(end),
    };

    match ended {
        EndedSide::App(end) => {
            finalize_bridge_close(&mut app_tx, &mut plugin_tx, end).await;
        }
        EndedSide::Plugin(end) => {
            finalize_bridge_close(&mut plugin_tx, &mut app_tx, end).await;
        }
    }
}

async fn forward_binary_direction(
    source: &mut SplitStream<WebSocket>,
    destination: &mut SplitSink<WebSocket, Message>,
) -> DirectionEnd {
    while let Some(item) = source.next().await {
        match item {
            Ok(Message::Binary(payload)) => {
                if destination.send(Message::Binary(payload)).await.is_err() {
                    return DirectionEnd::TransportEnded;
                }
            }
            Ok(Message::Text(_)) => return DirectionEnd::UnsupportedTextFrame,
            Ok(Message::Ping(_) | Message::Pong(_)) => {}
            Ok(Message::Close(frame)) => return DirectionEnd::PeerClosed(frame),
            Err(_) => return DirectionEnd::TransportEnded,
        }
    }
    DirectionEnd::TransportEnded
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
        DirectionEnd::TransportEnded => {
            let _ = other_tx.send(Message::Close(None)).await;
            let _ = other_tx.close().await;
        }
    }
}

fn sanitize_close_frame(frame: Option<CloseFrame>) -> Option<CloseFrame> {
    let frame = frame?;
    if !is_sendable_close_code(frame.code) {
        return None;
    }
    Some(frame)
}

const fn is_sendable_close_code(code: u16) -> bool {
    matches!(code, 1000..=4999) && !matches!(code, 1004 | 1005 | 1006 | 1015)
}

async fn close_socket(socket: &mut WebSocket, close: RelayClose) {
    let _ = socket.send(Message::Close(Some(close.into_frame()))).await;
}

#[cfg(test)]
mod mailbox_ws {
    use std::error::Error;
    use std::net::SocketAddr;
    use std::sync::Arc;
    use std::time::Duration;

    use axum::extract::ws::WebSocket;
    use futures_util::SinkExt;
    use futures_util::StreamExt;
    use serde_json::Value;
    use serde_json::json;
    use tokio::net::TcpListener;
    use tokio::sync::oneshot;
    use tokio_tungstenite::MaybeTlsStream;
    use tokio_tungstenite::WebSocketStream;
    use tokio_tungstenite::connect_async;
    use tokio_tungstenite::tungstenite::Bytes as TungsteniteBytes;
    use tokio_tungstenite::tungstenite::Error as WsError;
    use tokio_tungstenite::tungstenite::Message as ClientMessage;
    use tokio_tungstenite::tungstenite::protocol::CloseFrame as ClientCloseFrame;
    use tokio_tungstenite::tungstenite::protocol::frame::coding::CloseCode as ClientCloseCode;

    use super::CLOSE_CODE_PLUGIN_CONNECT_TIMEOUT;
    use super::CLOSE_CODE_PLUGIN_OFFLINE;
    use super::CLOSE_CODE_PLUGIN_REPLACED;
    use super::CLOSE_CODE_SESSION_NOT_FOUND;
    use super::CLOSE_CODE_UNSUPPORTED_DATA;
    use super::router;
    use crate::mailbox::domain::MailboxConfig;
    use crate::mailbox::domain::MailboxRegistry;
    use crate::mailbox::random_id::RandomSessionIdGenerator;
    use crate::server;

    type ClientWs = WebSocketStream<MaybeTlsStream<tokio::net::TcpStream>>;

    struct TestRelay {
        addr: SocketAddr,
        shutdown_tx: Option<oneshot::Sender<()>>,
        task: tokio::task::JoinHandle<std::io::Result<()>>,
    }

    impl TestRelay {
        async fn start(config: MailboxConfig) -> Result<Self, Box<dyn Error>> {
            let listener = TcpListener::bind("127.0.0.1:0").await?;
            let addr = listener.local_addr()?;
            let registry = Arc::new(MailboxRegistry::<WebSocket>::new(
                config,
                Arc::new(RandomSessionIdGenerator),
            ));
            let app = router(registry);
            let (shutdown_tx, shutdown_rx) = oneshot::channel::<()>();

            let task = tokio::spawn(async move {
                server::serve(listener, app, async move {
                    let _ = shutdown_rx.await;
                })
                .await
            });

            Ok(Self {
                addr,
                shutdown_tx: Some(shutdown_tx),
                task,
            })
        }

        fn ws_url(&self, path: &str) -> String {
            format!("ws://{}{path}", self.addr)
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
        let item = tokio::time::timeout(Duration::from_secs(3), ws.next())
            .await?
            .ok_or("websocket stream ended unexpectedly")?;
        Ok(item?)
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
    async fn should_close_app_with_plugin_offline_code_when_no_plugin_is_registered()
    -> Result<(), Box<dyn Error>> {
        let relay = TestRelay::start(MailboxConfig::default()).await?;

        let (mut app_ws, _) = connect_async(relay.ws_url("/v1/app/missing-mailbox")).await?;
        let close_code = read_close_code(&mut app_ws).await?;

        assert_eq!(close_code, CLOSE_CODE_PLUGIN_OFFLINE);
        relay.stop().await?;
        Ok(())
    }

    #[tokio::test]
    async fn should_signal_plugin_and_bridge_opaque_binary_frames_both_ways()
    -> Result<(), Box<dyn Error>> {
        let relay = TestRelay::start(MailboxConfig::default()).await?;

        let (mut control_ws, _) =
            connect_async(relay.ws_url("/v1/plugin/control/mailbox-01")).await?;
        let (mut app_ws, _) =
            connect_async(relay.ws_url("/v1/app/mailbox-01?device_id=iphone-15")).await?;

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
                    "mailbox_id": "mailbox-01",
                    "device_id": "iphone-15"
                }
            })
        );

        let data_path = format!("/v1/plugin/data/mailbox-01/{session_id}");
        let (mut plugin_ws, _) = connect_async(relay.ws_url(&data_path)).await?;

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

    #[tokio::test]
    async fn should_deliver_early_app_binary_frames_sent_before_plugin_attaches()
    -> Result<(), Box<dyn Error>> {
        let relay = TestRelay::start(MailboxConfig::default()).await?;

        let (mut control_ws, _) =
            connect_async(relay.ws_url("/v1/plugin/control/mailbox-early")).await?;
        let (mut app_ws, _) = connect_async(relay.ws_url("/v1/app/mailbox-early")).await?;

        let first_frame = vec![0xde, 0xad, 0xbe, 0xef];
        let second_frame = vec![0x01, 0x02, 0x03];
        app_ws
            .send(ClientMessage::Binary(TungsteniteBytes::from(
                first_frame.clone(),
            )))
            .await?;
        app_ws
            .send(ClientMessage::Binary(TungsteniteBytes::from(
                second_frame.clone(),
            )))
            .await?;

        let notification = read_json_text(&mut control_ws).await?;
        let session_id = notification
            .pointer("/params/session_id")
            .and_then(Value::as_str)
            .ok_or("missing session_id")?;
        let (mut plugin_ws, _) =
            connect_async(relay.ws_url(&format!("/v1/plugin/data/mailbox-early/{session_id}")))
                .await?;

        assert_eq!(
            next_message(&mut plugin_ws).await?,
            ClientMessage::Binary(TungsteniteBytes::from(first_frame))
        );
        assert_eq!(
            next_message(&mut plugin_ws).await?,
            ClientMessage::Binary(TungsteniteBytes::from(second_frame))
        );

        relay.stop().await?;
        Ok(())
    }

    #[tokio::test]
    async fn should_close_app_with_timeout_code_when_plugin_never_opens_data_socket()
    -> Result<(), Box<dyn Error>> {
        let config = MailboxConfig {
            connect_timeout: Duration::from_millis(80),
            ..MailboxConfig::default()
        };
        let relay = TestRelay::start(config).await?;

        let (mut control_ws, _) =
            connect_async(relay.ws_url("/v1/plugin/control/mailbox-timeout")).await?;
        let (mut app_ws, _) = connect_async(relay.ws_url("/v1/app/mailbox-timeout")).await?;

        let notification = read_json_text(&mut control_ws).await?;
        let session_id = notification
            .pointer("/params/session_id")
            .and_then(Value::as_str)
            .ok_or("missing session_id")?
            .to_owned();

        let close_code = read_close_code(&mut app_ws).await?;
        assert_eq!(close_code, CLOSE_CODE_PLUGIN_CONNECT_TIMEOUT);

        let (mut late_plugin_ws, _) =
            connect_async(relay.ws_url(&format!("/v1/plugin/data/mailbox-timeout/{session_id}")))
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

        let (mut first_control, _) =
            connect_async(relay.ws_url("/v1/plugin/control/mailbox-swap")).await?;
        let (mut first_app, _) = connect_async(relay.ws_url("/v1/app/mailbox-swap")).await?;
        let _ = read_json_text(&mut first_control).await?;

        let (mut second_control, _) =
            connect_async(relay.ws_url("/v1/plugin/control/mailbox-swap")).await?;

        assert_eq!(
            read_close_code(&mut first_control).await?,
            CLOSE_CODE_PLUGIN_REPLACED
        );
        assert_eq!(
            read_close_code(&mut first_app).await?,
            CLOSE_CODE_PLUGIN_OFFLINE
        );

        let (_second_app, _) = connect_async(relay.ws_url("/v1/app/mailbox-swap")).await?;
        let notification = read_json_text(&mut second_control).await?;
        assert_eq!(notification.get("method"), Some(&json!("app_connect")));

        relay.stop().await?;
        Ok(())
    }

    #[tokio::test]
    async fn should_reject_text_frames_on_data_channel_with_unsupported_data_code()
    -> Result<(), Box<dyn Error>> {
        let relay = TestRelay::start(MailboxConfig::default()).await?;

        let (mut control_ws, _) =
            connect_async(relay.ws_url("/v1/plugin/control/mailbox-text")).await?;
        let (mut app_ws, _) = connect_async(relay.ws_url("/v1/app/mailbox-text")).await?;
        let notification = read_json_text(&mut control_ws).await?;
        let session_id = notification
            .pointer("/params/session_id")
            .and_then(Value::as_str)
            .ok_or("missing session_id")?;
        let (mut plugin_ws, _) =
            connect_async(relay.ws_url(&format!("/v1/plugin/data/mailbox-text/{session_id}")))
                .await?;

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

        let (mut control_ws, _) =
            connect_async(relay.ws_url("/v1/plugin/control/mailbox-close")).await?;
        let (mut app_ws, _) = connect_async(relay.ws_url("/v1/app/mailbox-close")).await?;
        let notification = read_json_text(&mut control_ws).await?;
        let session_id = notification
            .pointer("/params/session_id")
            .and_then(Value::as_str)
            .ok_or("missing session_id")?;
        let (mut plugin_ws, _) =
            connect_async(relay.ws_url(&format!("/v1/plugin/data/mailbox-close/{session_id}")))
                .await?;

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

        let (mut control_ws, _) =
            connect_async(relay.ws_url("/v1/plugin/control/mailbox-multi")).await?;
        let (mut app_one, _) =
            connect_async(relay.ws_url("/v1/app/mailbox-multi?device_id=dev-1")).await?;
        let (mut app_two, _) =
            connect_async(relay.ws_url("/v1/app/mailbox-multi?device_id=dev-2")).await?;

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

        let (mut plugin_one, _) =
            connect_async(relay.ws_url(&format!("/v1/plugin/data/mailbox-multi/{session_one}")))
                .await?;
        let (mut plugin_two, _) =
            connect_async(relay.ws_url(&format!("/v1/plugin/data/mailbox-multi/{session_two}")))
                .await?;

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
        let (mut control_ws, _) =
            connect_async(relay.ws_url("/v1/plugin/control/mailbox-rpc")).await?;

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

    #[tokio::test]
    async fn should_reject_invalid_identifiers_with_http_400_before_upgrade()
    -> Result<(), Box<dyn Error>> {
        let relay = TestRelay::start(MailboxConfig::default()).await?;

        let invalid_mailbox = connect_async(relay.ws_url("/v1/app/bad.mailbox")).await;
        match invalid_mailbox {
            Err(WsError::Http(response)) => assert_eq!(response.status().as_u16(), 400),
            other => {
                return Err(format!("expected HTTP 400 error, got {other:?}").into());
            }
        }

        let invalid_device =
            connect_async(relay.ws_url("/v1/app/good-mailbox?device_id=bad%20id")).await;
        match invalid_device {
            Err(WsError::Http(response)) => assert_eq!(response.status().as_u16(), 400),
            other => {
                return Err(format!("expected HTTP 400 error, got {other:?}").into());
            }
        }

        relay.stop().await?;
        Ok(())
    }
}
