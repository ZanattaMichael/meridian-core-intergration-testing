//! The result schema: what every endpoint answers with.
//!
//! The JSON shape is fixed by `schemas/probe-report.schema.json` at the root
//! of the repository. A change here is a change there, and to `SCHEMA`.

use serde::{Deserialize, Serialize};
use serde_json::Value;

/// The value of the `schema` field of every report and case result.
pub const SCHEMA: &str = "meridian-probe/v1";

/// How one case ended.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Status {
    /// The check ran and what it checked is as expected.
    Pass,
    /// The check ran and found something wrong.
    Fail,
    /// The check was not configured for this deployment.
    Skip,
    /// The check could not run (a bug or a misconfiguration of the probe).
    Error,
}

impl Status {
    /// Whether a report holding this status is still a pass.
    pub fn is_ok(self) -> bool {
        matches!(self, Status::Pass | Status::Skip)
    }
}

/// One case: one check the service made of itself or of what it depends on.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CaseResult {
    pub schema: String,
    pub id: String,
    pub description: String,
    pub status: Status,
    pub duration_ms: u64,
    pub message: String,
    /// What the check saw, by name. Never holds a secret.
    pub details: Value,
}

/// The service that answered.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Service {
    pub name: String,
    pub version: String,
    pub instance: String,
    pub platform: String,
    pub started_at: String,
}

/// How many cases ended each way.
#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct Summary {
    pub total: usize,
    pub pass: usize,
    pub fail: usize,
    pub skip: usize,
    pub error: usize,
}

/// Every case, run once, and what they came to together.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Report {
    pub schema: String,
    pub service: Service,
    pub checked_at: String,
    /// `pass` when no case failed or errored, otherwise `fail`.
    pub status: Status,
    pub summary: Summary,
    pub cases: Vec<CaseResult>,
}

impl Report {
    pub fn new(service: Service, checked_at: String, cases: Vec<CaseResult>) -> Report {
        let mut summary = Summary {
            total: cases.len(),
            ..Summary::default()
        };
        for case in &cases {
            match case.status {
                Status::Pass => summary.pass += 1,
                Status::Fail => summary.fail += 1,
                Status::Skip => summary.skip += 1,
                Status::Error => summary.error += 1,
            }
        }
        let status = if summary.fail + summary.error == 0 {
            Status::Pass
        } else {
            Status::Fail
        };
        Report {
            schema: SCHEMA.to_string(),
            service,
            checked_at,
            status,
            summary,
            cases,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn case(id: &str, status: Status) -> CaseResult {
        CaseResult {
            schema: SCHEMA.into(),
            id: id.into(),
            description: String::new(),
            status,
            duration_ms: 0,
            message: String::new(),
            details: Value::Null,
        }
    }

    fn service() -> Service {
        Service {
            name: "p".into(),
            version: "0".into(),
            instance: "i".into(),
            platform: "test".into(),
            started_at: "1970-01-01T00:00:00Z".into(),
        }
    }

    #[test]
    fn a_skip_is_still_a_pass() {
        let r = Report::new(
            service(),
            String::new(),
            vec![case("a", Status::Pass), case("b", Status::Skip)],
        );
        assert_eq!(r.status, Status::Pass);
        assert_eq!(r.summary.skip, 1);
    }

    #[test]
    fn an_error_fails_the_report() {
        let r = Report::new(service(), String::new(), vec![case("a", Status::Error)]);
        assert_eq!(r.status, Status::Fail);
        assert_eq!(r.summary.error, 1);
    }

    #[test]
    fn fields_are_camel_case() {
        let json = serde_json::to_value(case("a", Status::Pass)).unwrap();
        assert!(json.get("durationMs").is_some());
        assert_eq!(json["status"], "pass");
    }
}
