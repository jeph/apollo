use std::sync::Arc;

use axum::Json;
use axum::Router;
use axum::extract::State;
use axum::routing::get;
use serde::Deserialize;
use serde::Serialize;

use crate::health::domain::HealthReport;
use crate::health::domain::HealthReporter;
use crate::health::domain::ServiceState;

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
struct HealthResponseDto {
    status: String,
    service: String,
}

impl From<HealthReport> for HealthResponseDto {
    fn from(report: HealthReport) -> Self {
        let status = match report.status {
            ServiceState::Ok => String::from("ok"),
        };

        Self {
            status,
            service: report.service,
        }
    }
}

pub fn router(reporter: Arc<dyn HealthReporter>) -> Router {
    Router::new()
        .route("/health", get(get_health))
        .with_state(reporter)
}

async fn get_health(State(reporter): State<Arc<dyn HealthReporter>>) -> Json<HealthResponseDto> {
    Json(HealthResponseDto::from(reporter.check_health()))
}

#[cfg(test)]
mod health_http {
    use std::error::Error;
    use std::sync::Arc;

    use axum::body::Body;
    use axum::http::Request;
    use axum::http::StatusCode;
    use http_body_util::BodyExt;
    use tower::ServiceExt;

    use super::HealthResponseDto;
    use super::router;
    use crate::health::domain::HealthReport;
    use crate::health::domain::HealthReporter;
    use crate::health::domain::ServiceState;

    struct FakeHealthReporter {
        report: HealthReport,
    }

    impl HealthReporter for FakeHealthReporter {
        fn check_health(&self) -> HealthReport {
            self.report.clone()
        }
    }

    #[tokio::test]
    async fn should_return_ok_json_health_response() -> Result<(), Box<dyn Error>> {
        let reporter = Arc::new(FakeHealthReporter {
            report: HealthReport {
                status: ServiceState::Ok,
                service: String::from("test-service"),
            },
        });
        let app = router(reporter);
        let request = Request::builder().uri("/health").body(Body::empty())?;
        let expected_body = HealthResponseDto {
            status: String::from("ok"),
            service: String::from("test-service"),
        };

        let response = app.oneshot(request).await?;
        let status = response.status();
        let bytes = response.into_body().collect().await?.to_bytes();
        let actual_body: HealthResponseDto = serde_json::from_slice(&bytes)?;

        assert_eq!(status, StatusCode::OK);
        assert_eq!(actual_body, expected_body);
        Ok(())
    }
}
