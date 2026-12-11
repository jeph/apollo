use std::io;
use std::sync::Arc;

use axum::Router;
use tokio::net::TcpListener;

use crate::health::domain::HealthReporter;
use crate::health::http;

pub fn build_router(reporter: Arc<dyn HealthReporter>) -> Router {
    http::router(reporter)
}

pub async fn serve<F>(listener: TcpListener, router: Router, shutdown: F) -> io::Result<()>
where
    F: Future<Output = ()> + Send + 'static,
{
    axum::serve(listener, router)
        .with_graceful_shutdown(shutdown)
        .await
}

#[cfg(test)]
mod server_lifecycle {
    use std::error::Error;
    use std::sync::Arc;

    use tokio::net::TcpListener;
    use tokio::sync::oneshot;

    use super::build_router;
    use super::serve;
    use crate::health::domain::StaticHealthReporter;

    #[tokio::test]
    async fn should_start_and_stop_gracefully_on_shutdown_signal() -> Result<(), Box<dyn Error>> {
        let listener = TcpListener::bind("127.0.0.1:0").await?;
        let reporter = Arc::new(StaticHealthReporter::new("apollo-relay"));
        let router = build_router(reporter);
        let (shutdown_tx, shutdown_rx) = oneshot::channel::<()>();

        let server_task = tokio::spawn(async move {
            serve(listener, router, async move {
                let _ = shutdown_rx.await;
            })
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
