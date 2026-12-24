use std::io;
use std::net::SocketAddr;
use std::pin::Pin;
use std::sync::Arc;
use std::task::{Context, Poll};
use std::time::Duration;

use axum::Router;
use axum::extract::ws::WebSocket;
use axum::middleware;
use hyper::server::conn::http1;
use hyper::service;
use hyper_util::rt::TokioIo;
use tokio::io::{AsyncRead, AsyncWrite, ReadBuf};
use tokio::net::{TcpListener, TcpStream};
use tokio::task::JoinSet;
use tokio::time::{self, Instant, MissedTickBehavior};

use crate::admission::{Admission, Lease, Limits, RelayPassword, password, proxy_dns};
use crate::health::domain::HealthReporter;
use crate::health::http;
use crate::mailbox::domain::MailboxRegistry;
use crate::mailbox::ws;
use crate::push::PushService;

pub fn build_router(
    reporter: Arc<dyn HealthReporter>,
    registry: Arc<MailboxRegistry<WebSocket>>,
    push: Option<PushService>,
    password: Option<RelayPassword>,
) -> Router {
    let mut sockets = ws::router(registry, push);
    if let Some(password) = password {
        sockets = sockets.route_layer(middleware::from_fn_with_state(
            Arc::new(password),
            password::require,
        ));
    }
    http::router(reporter).merge(sockets)
}

pub async fn serve<F>(
    listener: TcpListener,
    router: Router,
    shutdown: F,
    mut limits: Limits,
) -> io::Result<()>
where
    F: Future<Output = ()> + Send + 'static,
{
    let timeout = limits.http_timeout;
    let names = std::mem::take(&mut limits.proxy_hosts);
    tracing::info!(
        enabled = !names.is_empty() || !limits.trusted_proxies.is_empty(),
        fixed_addresses = limits.trusted_proxies.len(),
        hostnames = names.len(),
        "trusted proxy configuration"
    );
    let admission = Admission::new(limits);
    let proxy_updates = proxy_dns::monitor(&admission, &names);
    tokio::pin!(proxy_updates);
    let mut tasks = JoinSet::new();
    let mut http_timeouts = 0;
    let mut http_errors = 0;
    let mut report = time::interval(Duration::from_secs(30));
    report.set_missed_tick_behavior(MissedTickBehavior::Skip);
    report.tick().await;
    tokio::pin!(shutdown);
    loop {
        tokio::select! {
            biased;
            () = &mut shutdown => break,
            () = &mut proxy_updates, if !names.is_empty() => break,
            _ = report.tick() => admission.report(http_timeouts, http_errors),
            Some(result) = tasks.join_next(), if !tasks.is_empty() => match result {
                Ok(HttpOutcome::Complete) => (),
                Ok(HttpOutcome::Timeout) => http_timeouts += 1,
                Ok(HttpOutcome::Failed) | Err(_) => http_errors += 1,
            },
            incoming = accept(&listener) => {
                let (stream, address) = match incoming {
                    Ok(incoming) => incoming,
                    Err(error) => {
                        tracing::warn!(%error, "TCP accept failed");
                        time::sleep(Duration::from_secs(1)).await;
                        continue;
                    }
                };
                if let Some(lease) = admission.accept(address.ip()) {
                    tasks.spawn(serve_http(stream, lease, router.clone(), Instant::now() + timeout));
                }
            }
        }
    }
    drop(listener);
    while tasks.join_next().await.is_some() {}
    admission.report(http_timeouts, http_errors);
    Ok(())
}

async fn accept(listener: &TcpListener) -> io::Result<(TcpStream, SocketAddr)> {
    let (stream, address) = listener.accept().await?;
    if let Err(error) = stream.set_nodelay(true) {
        tracing::debug!(%error, "failed to disable packet coalescing");
    }
    Ok((stream, address))
}

enum HttpOutcome {
    Complete,
    Timeout,
    Failed,
}

async fn serve_http(
    stream: TcpStream,
    lease: Arc<Lease>,
    router: Router,
    deadline: Instant,
) -> HttpOutcome {
    use tower::ServiceExt;

    let connection = lease.connection();
    let io = TokioIo::new(LeasedStream {
        stream,
        _lease: lease,
    });
    let service = service::service_fn(move |mut request| {
        request.extensions_mut().insert(connection.clone());
        router.clone().oneshot(request)
    });
    let http = http1::Builder::new()
        .keep_alive(false)
        .max_buf_size(16 * 1024)
        .serve_connection(io, service)
        .with_upgrades();
    match time::timeout_at(deadline, http).await {
        Ok(Ok(())) => HttpOutcome::Complete,
        Ok(Err(_)) => HttpOutcome::Failed,
        Err(_) => HttpOutcome::Timeout,
    }
}

struct LeasedStream {
    stream: TcpStream,
    _lease: Arc<Lease>,
}

impl AsyncRead for LeasedStream {
    fn poll_read(
        mut self: Pin<&mut Self>,
        cx: &mut Context<'_>,
        buf: &mut ReadBuf<'_>,
    ) -> Poll<io::Result<()>> {
        Pin::new(&mut self.stream).poll_read(cx, buf)
    }
}

impl AsyncWrite for LeasedStream {
    fn poll_write(
        mut self: Pin<&mut Self>,
        cx: &mut Context<'_>,
        buf: &[u8],
    ) -> Poll<io::Result<usize>> {
        Pin::new(&mut self.stream).poll_write(cx, buf)
    }

    fn poll_flush(mut self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<io::Result<()>> {
        Pin::new(&mut self.stream).poll_flush(cx)
    }

    fn poll_shutdown(mut self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<io::Result<()>> {
        Pin::new(&mut self.stream).poll_shutdown(cx)
    }
}

#[cfg(test)]
mod server_lifecycle {
    use std::error::Error;
    use std::sync::Arc;
    use std::time::Duration;

    use axum::extract::ws::WebSocket;
    use tokio::io::{AsyncReadExt, AsyncWriteExt};
    use tokio::net::{TcpListener, TcpStream};
    use tokio::sync::oneshot;
    use tokio::time;
    use tokio_tungstenite::connect_async;
    use tokio_tungstenite::tungstenite::Error as WsError;
    use tokio_tungstenite::tungstenite::client::IntoClientRequest;

    use super::{accept, build_router, serve};
    use crate::admission::password::PASSWORD_HEADER;
    use crate::admission::{Limits, RelayPassword};
    use crate::health::domain::StaticHealthReporter;
    use crate::health::http;
    use crate::mailbox::domain::MailboxConfig;
    use crate::mailbox::domain::MailboxRegistry;
    use crate::mailbox::random_id::RandomSessionIdGenerator;

    #[tokio::test]
    async fn should_expire_partial_headers_and_recover_the_only_http_slot()
    -> Result<(), Box<dyn Error>> {
        let limits = Limits::from_env(|key| match key {
            "RELAY_MAX_HTTP_CONNECTIONS" => Some("1".to_owned()),
            "RELAY_HTTP_TIMEOUT_MS" => Some("200".to_owned()),
            _ => None,
        })?;
        let listener = TcpListener::bind("127.0.0.1:0").await?;
        let address = listener.local_addr()?;
        let router = http::router(Arc::new(StaticHealthReporter::new("apollo-relay")));
        let (stop, shutdown) = oneshot::channel::<()>();
        let server = tokio::spawn(serve(
            listener,
            router,
            async move {
                let _ = shutdown.await;
            },
            limits,
        ));
        let mut partial = TcpStream::connect(address).await?;
        partial
            .write_all(b"GET /health HTTP/1.1\r\nHost: localhost\r\n")
            .await?;
        let mut response = String::new();
        time::timeout(
            Duration::from_secs(2),
            partial.read_to_string(&mut response),
        )
        .await??;
        assert_eq!(response, "");

        let mut probe = TcpStream::connect(address).await?;
        probe
            .write_all(b"GET /health HTTP/1.1\r\nHost: localhost\r\nConnection: keep-alive\r\n\r\n")
            .await?;
        time::timeout(Duration::from_secs(2), probe.read_to_string(&mut response)).await??;
        assert!(response.starts_with("HTTP/1.1 200 OK\r\n"), "{response}");
        assert!(
            response
                .to_ascii_lowercase()
                .contains("\r\nconnection: close\r\n"),
            "{response}"
        );
        stop.send(()).map_err(|()| "server stopped unexpectedly")?;
        server.await??;
        Ok(())
    }

    #[tokio::test]
    async fn should_reject_clients_without_the_password_before_they_take_a_websocket_slot()
    -> Result<(), Box<dyn Error>> {
        let limits = Limits::from_env(|key| match key {
            "RELAY_UPGRADE_BURST" | "RELAY_UPGRADES_PER_MINUTE" => Some("1".to_owned()),
            _ => None,
        })?;
        let listener = TcpListener::bind("127.0.0.1:0").await?;
        let address = listener.local_addr()?;
        let router = build_router(
            Arc::new(StaticHealthReporter::new("apollo-relay")),
            Arc::new(MailboxRegistry::<WebSocket>::new(
                MailboxConfig::default(),
                Arc::new(RandomSessionIdGenerator),
            )),
            None,
            RelayPassword::from_env_value(Some("open sesame".into()))?,
        );
        let (stop, shutdown) = oneshot::channel::<()>();
        let server = tokio::spawn(serve(
            listener,
            router,
            async move {
                let _ = shutdown.await;
            },
            limits,
        ));

        for path in [
            "/v2/plugin/control",
            "/v2/plugin/data",
            "/v2/app/mailbox?device_id=phone-1",
        ] {
            for password in [None, Some("b3BlbiBzZXNhbWU_"), Some("open sesame")] {
                let mut request = format!("ws://{address}{path}").into_client_request()?;
                if let Some(password) = password {
                    request
                        .headers_mut()
                        .insert(PASSWORD_HEADER, password.parse()?);
                }
                let Err(WsError::Http(response)) = connect_async(request).await else {
                    return Err(format!("expected {path} to refuse {password:?}").into());
                };
                assert_eq!(response.status().as_u16(), 401, "{path} {password:?}");
            }
        }

        let mut probe = TcpStream::connect(address).await?;
        probe
            .write_all(b"GET /health HTTP/1.1\r\nHost: localhost\r\n\r\n")
            .await?;
        let mut response = String::new();
        time::timeout(Duration::from_secs(2), probe.read_to_string(&mut response)).await??;
        assert!(response.starts_with("HTTP/1.1 200 OK\r\n"), "{response}");

        let mut request = format!("ws://{address}/v2/plugin/control").into_client_request()?;
        request
            .headers_mut()
            .insert(PASSWORD_HEADER, "b3BlbiBzZXNhbWU".parse()?);
        let (admitted, _) = connect_async(request).await?;
        drop(admitted);

        stop.send(()).map_err(|()| "server stopped unexpectedly")?;
        server.await??;
        Ok(())
    }

    #[tokio::test]
    async fn should_send_small_frames_without_waiting_for_acknowledgements()
    -> Result<(), Box<dyn Error>> {
        let listener = TcpListener::bind("127.0.0.1:0").await?;
        let _client = TcpStream::connect(listener.local_addr()?).await?;

        let (accepted, _) = accept(&listener).await?;

        assert!(accepted.nodelay()?);
        Ok(())
    }

    #[tokio::test]
    async fn should_start_and_stop_gracefully_on_shutdown_signal() -> Result<(), Box<dyn Error>> {
        let listener = TcpListener::bind("127.0.0.1:0").await?;
        let reporter = Arc::new(StaticHealthReporter::new("apollo-relay"));
        let registry = Arc::new(MailboxRegistry::<WebSocket>::new(
            MailboxConfig::default(),
            Arc::new(RandomSessionIdGenerator),
        ));
        let router = build_router(reporter, registry, None, None);
        let (shutdown_tx, shutdown_rx) = oneshot::channel::<()>();

        let server_task = tokio::spawn(async move {
            serve(
                listener,
                router,
                async move {
                    let _ = shutdown_rx.await;
                },
                Limits::default(),
            )
            .await
        });

        shutdown_tx
            .send(())
            .map_err(|()| "shutdown receiver dropped")?;
        let result = server_task.await?;

        assert!(
            result.is_ok(),
            "expected server to shut down cleanly: {result:?}"
        );
        Ok(())
    }
}
