use std::env;
use std::process::ExitCode;
use std::sync::Arc;

use tokio::net::TcpListener;
use tokio::signal;
use tracing_subscriber::EnvFilter;

use apollo_relay::config::ServerConfig;
use apollo_relay::health::domain::StaticHealthReporter;
use apollo_relay::server;

const BIND_ADDR_ENV: &str = "RELAY_BIND_ADDR";
const SERVICE_NAME: &str = env!("CARGO_PKG_NAME");

#[tokio::main]
async fn main() -> ExitCode {
    init_tracing();

    let raw_bind_addr = env::var(BIND_ADDR_ENV).ok();
    let config = match ServerConfig::from_bind_addr(raw_bind_addr.as_deref()) {
        Ok(config) => config,
        Err(error) => {
            tracing::error!(%error, "failed to load server configuration");
            return ExitCode::FAILURE;
        }
    };

    let listener = match TcpListener::bind(config.bind_addr).await {
        Ok(listener) => listener,
        Err(error) => {
            tracing::error!(bind_addr = %config.bind_addr, %error, "failed to bind TCP listener");
            return ExitCode::FAILURE;
        }
    };

    tracing::info!(bind_addr = %config.bind_addr, service = SERVICE_NAME, "server listening");

    let reporter = Arc::new(StaticHealthReporter::new(SERVICE_NAME));
    let router = server::build_router(reporter);

    if let Err(error) = server::serve(listener, router, shutdown_signal()).await {
        tracing::error!(%error, "server exited with error");
        return ExitCode::FAILURE;
    }

    ExitCode::SUCCESS
}

fn init_tracing() {
    let filter = EnvFilter::try_from_default_env().unwrap_or_else(|_| EnvFilter::new("info"));
    tracing_subscriber::fmt().with_env_filter(filter).init();
}

async fn shutdown_signal() {
    if let Err(error) = signal::ctrl_c().await {
        tracing::error!(%error, "failed to listen for shutdown signal");
    }
}
