#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ServiceState {
    Ok,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HealthReport {
    pub status: ServiceState,
    pub service: String,
}

pub trait HealthReporter: Send + Sync {
    fn check_health(&self) -> HealthReport;
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct StaticHealthReporter {
    service: String,
}

impl StaticHealthReporter {
    #[must_use]
    pub fn new(service: impl Into<String>) -> Self {
        Self {
            service: service.into(),
        }
    }
}

impl HealthReporter for StaticHealthReporter {
    fn check_health(&self) -> HealthReport {
        HealthReport {
            status: ServiceState::Ok,
            service: self.service.clone(),
        }
    }
}

#[cfg(test)]
mod static_health_reporter {
    use super::HealthReport;
    use super::HealthReporter;
    use super::ServiceState;
    use super::StaticHealthReporter;

    #[test]
    fn should_report_ok_health_with_configured_service_name() {
        let reporter = StaticHealthReporter::new("apollo-relay");
        let expected = HealthReport {
            status: ServiceState::Ok,
            service: String::from("apollo-relay"),
        };

        let actual = reporter.check_health();

        assert_eq!(actual, expected);
    }
}
