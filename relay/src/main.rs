use std::env;
use std::process::ExitCode;
use std::sync::Arc;

use axum::extract::ws::WebSocket;
use tokio::net::TcpListener;
use tokio::signal;
use tracing_subscriber::EnvFilter;

use apollo_relay::admission::{Limits, RelayPassword};
use apollo_relay::config;
use apollo_relay::config::BuildProfile;
use apollo_relay::config::LogFormat;
use apollo_relay::config::ServerConfig;
use apollo_relay::health::domain::StaticHealthReporter;
use apollo_relay::mailbox::domain::MailboxRegistry;
use apollo_relay::mailbox::random_id::RandomSessionIdGenerator;
use apollo_relay::push;
use apollo_relay::server;

const BIND_ADDR_ENV: &str = "RELAY_BIND_ADDR";
const CREDENTIALS_ENV: &str = "GOOGLE_APPLICATION_CREDENTIALS";
const LOG_FILTER_ENV: &str = "RUST_LOG";
const CONNECT_TIMEOUT_MS_ENV: &str = "RELAY_CONNECT_TIMEOUT_MS";
const PASSWORD_ENV: &str = "RELAY_PASSWORD";
const SERVICE_NAME: &str = env!("CARGO_PKG_NAME");

#[tokio::main]
async fn main() -> ExitCode {
    let profile = BuildProfile::current();
    let raw_bind_addr = env::var(BIND_ADDR_ENV).ok();
    let raw_log_filter = env::var(LOG_FILTER_ENV).ok();
    let raw_connect_timeout_ms = env::var(CONNECT_TIMEOUT_MS_ENV).ok();

    let resolved_log_filter = config::resolve_log_filter(raw_log_filter.as_deref(), profile);
    init_tracing(profile, &resolved_log_filter);

    let server_config = match ServerConfig::from_env_values(
        raw_bind_addr.as_deref(),
        raw_log_filter.as_deref(),
        raw_connect_timeout_ms.as_deref(),
        profile,
    ) {
        Ok(server_config) => server_config,
        Err(error) => {
            tracing::error!(%error, "failed to load server configuration");
            return ExitCode::FAILURE;
        }
    };

    let mailbox = match server_config.mailbox.with_limits(|key| env::var(key).ok()) {
        Ok(mailbox) => mailbox,
        Err(error) => {
            tracing::error!(%error, "failed to configure mailbox limits");
            return ExitCode::FAILURE;
        }
    };
    let limits = match Limits::from_env(|key| {
        env::var_os(key).map(|value| value.into_string().unwrap_or_default())
    }) {
        Ok(limits) => limits,
        Err(error) => {
            tracing::error!(%error, "failed to configure connection limits");
            return ExitCode::FAILURE;
        }
    };

    let password = match RelayPassword::from_env_value(env::var_os(PASSWORD_ENV)) {
        Ok(password) => password,
        Err(error) => {
            tracing::error!(%error, "failed to configure the relay password");
            return ExitCode::FAILURE;
        }
    };

    let push = match env::var_os(CREDENTIALS_ENV)
        .as_deref()
        .map(|path| {
            let keys = env::var_os("RELAY_PUSH_GRANT_KEY_FILE")
                .ok_or("FCM requires RELAY_PUSH_GRANT_KEY_FILE")?;
            push::from_service_account(path.as_ref(), keys.as_ref())
        })
        .transpose()
    {
        Ok(sender) => sender,
        Err(error) => {
            tracing::error!(%error, "failed to configure FCM delivery");
            return ExitCode::FAILURE;
        }
    };

    let listener = match TcpListener::bind(server_config.bind_addr).await {
        Ok(listener) => listener,
        Err(error) => {
            tracing::error!(
                bind_addr = %server_config.bind_addr,
                %error,
                "failed to bind TCP listener"
            );
            return ExitCode::FAILURE;
        }
    };

    tracing::info!(
        bind_addr = %server_config.bind_addr,
        service = SERVICE_NAME,
        profile = server_config.profile.as_str(),
        log_filter = %server_config.log_filter,
        connect_timeout_ms = mailbox.connect_timeout.as_millis(),
        password_required = password.is_some(),
        "server listening"
    );
    tracing::debug!(
        bind_addr = %server_config.bind_addr,
        "debug diagnostics enabled"
    );

    let reporter = Arc::new(StaticHealthReporter::new(SERVICE_NAME));
    let id_generator = Arc::new(RandomSessionIdGenerator);
    let registry = Arc::new(MailboxRegistry::<WebSocket>::new(mailbox, id_generator));
    let router = server::build_router(reporter, registry, push, password);

    if let Err(error) = server::serve(listener, router, shutdown_signal(), limits).await {
        tracing::error!(%error, "server exited with error");
        return ExitCode::FAILURE;
    }

    ExitCode::SUCCESS
}

fn init_tracing(profile: BuildProfile, filter_directives: &str) {
    let filter = EnvFilter::try_new(filter_directives)
        .unwrap_or_else(|_| EnvFilter::new(profile.default_log_filter()));

    match profile.log_format() {
        LogFormat::Pretty => {
            tracing_subscriber::fmt()
                .with_env_filter(filter)
                .with_target(true)
                .with_file(true)
                .with_line_number(true)
                .init();
        }
        LogFormat::Json => {
            tracing_subscriber::fmt()
                .json()
                .with_env_filter(filter)
                .init();
        }
    }
}

async fn shutdown_signal() {
    if let Err(error) = signal::ctrl_c().await {
        tracing::error!(%error, "failed to listen for shutdown signal");
    }
}
