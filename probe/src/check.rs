//! `meridian-probe check`: asks a running probe for its report and turns it
//! into a verdict a pipeline can use, with JUnit XML for the test reporter.

use crate::http;
use crate::report::{Report, SCHEMA, Status};
use std::fmt::Write as _;
use std::time::{Duration, Instant};

pub struct CheckArgs {
    /// The probe's base URL, `http://host:port`.
    pub url: String,
    /// Cases that must pass: a `skip` of one of these is a failure.
    pub require: Vec<String>,
    /// How long to keep asking while the probe is not up or not passing yet.
    pub wait: Duration,
    pub junit: Option<String>,
    /// Write the report as JSON here.
    pub out: Option<String>,
    /// Create this file only when the check passes, so a configuration
    /// management `exec` with `creates:` runs the check until it has passed
    /// once and then reports no change.
    pub pass_marker: Option<String>,
}

/// What the check came to: the report, if one came back, and the problems.
pub struct Verdict {
    pub report: Option<Report>,
    pub problems: Vec<String>,
}

impl Verdict {
    pub fn passed(&self) -> bool {
        self.report.is_some() && self.problems.is_empty()
    }
}

/// Judges a report against the required cases.
pub fn judge(report: &Report, require: &[String]) -> Vec<String> {
    let mut problems = Vec::new();
    if report.schema != SCHEMA {
        problems.push(format!(
            "schema is {:?}, expected {SCHEMA:?}",
            report.schema
        ));
    }
    for c in &report.cases {
        if matches!(c.status, Status::Fail | Status::Error) {
            problems.push(format!("{}: {:?}: {}", c.id, c.status, c.message));
        }
    }
    for id in require {
        match report.cases.iter().find(|c| &c.id == id) {
            None => problems.push(format!("{id}: required, but the report has no such case")),
            Some(c) if c.status == Status::Skip => {
                problems.push(format!("{id}: required, but skipped: {}", c.message))
            }
            Some(_) => {}
        }
    }
    problems
}

/// Fetches the report, retrying until it passes or `wait` runs out.
pub async fn check(args: &CheckArgs) -> Verdict {
    let url = format!("{}/v1/report", args.url.trim_end_matches('/'));
    let deadline = Instant::now() + args.wait;
    loop {
        let verdict = match http::get(&url, Duration::from_secs(30)).await {
            Ok(resp) => match serde_json::from_str::<Report>(&resp.body) {
                Ok(report) => {
                    let problems = judge(&report, &args.require);
                    Verdict {
                        report: Some(report),
                        problems,
                    }
                }
                Err(e) => Verdict {
                    report: None,
                    problems: vec![format!(
                        "{url}: HTTP {} with a body that is not a report: {e}",
                        resp.status
                    )],
                },
            },
            Err(e) => Verdict {
                report: None,
                problems: vec![e],
            },
        };
        if verdict.passed() || Instant::now() >= deadline {
            return verdict;
        }
        tokio::time::sleep(Duration::from_secs(5)).await;
    }
}

/// The report's JSON as the probe sent it, whatever its cases say: what a
/// reader such as Meridian's `verify.endpoints` judges for itself. Retries
/// until a report comes back or `wait` runs out.
pub async fn fetch_report(base: &str, wait: Duration) -> Result<String, String> {
    let url = format!("{}/v1/report", base.trim_end_matches('/'));
    let deadline = Instant::now() + wait;
    loop {
        let attempt = match http::get(&url, Duration::from_secs(30)).await {
            Ok(resp) => match serde_json::from_str::<Report>(&resp.body) {
                Ok(_) => return Ok(resp.body),
                Err(e) => format!(
                    "{url}: HTTP {} with a body that is not a report: {e}",
                    resp.status
                ),
            },
            Err(e) => e,
        };
        if Instant::now() >= deadline {
            return Err(attempt);
        }
        tokio::time::sleep(Duration::from_secs(2)).await;
    }
}

fn escape(s: &str) -> String {
    s.replace('&', "&amp;")
        .replace('<', "&lt;")
        .replace('>', "&gt;")
        .replace('"', "&quot;")
}

/// The verdict as JUnit XML: one testsuite per service, one testcase per case.
pub fn junit(verdict: &Verdict, suite: &str) -> String {
    let mut x = String::from("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n");
    let Some(r) = &verdict.report else {
        let _ = writeln!(
            x,
            "<testsuites><testsuite name=\"{}\" tests=\"1\" failures=\"0\" errors=\"1\"><testcase name=\"report\"><error message=\"{}\"/></testcase></testsuite></testsuites>",
            escape(suite),
            escape(&verdict.problems.join("; "))
        );
        return x;
    };
    let _ = writeln!(
        x,
        "<testsuites><testsuite name=\"{}\" tests=\"{}\" failures=\"{}\" errors=\"{}\" skipped=\"{}\">",
        escape(suite),
        r.summary.total,
        r.summary.fail,
        r.summary.error,
        r.summary.skip
    );
    for c in &r.cases {
        let _ = write!(
            x,
            "  <testcase classname=\"{}\" name=\"{}\" time=\"{:.3}\">",
            escape(&r.service.name),
            escape(&c.id),
            c.duration_ms as f64 / 1000.0
        );
        match c.status {
            Status::Pass => {}
            Status::Skip => {
                let _ = write!(x, "<skipped message=\"{}\"/>", escape(&c.message));
            }
            Status::Fail => {
                let _ = write!(x, "<failure message=\"{}\"/>", escape(&c.message));
            }
            Status::Error => {
                let _ = write!(x, "<error message=\"{}\"/>", escape(&c.message));
            }
        }
        x.push_str("</testcase>\n");
    }
    x.push_str("</testsuite></testsuites>\n");
    x
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::report::{CaseResult, Service};
    use serde_json::Value;

    fn report(cases: &[(&str, Status)]) -> Report {
        Report::new(
            Service {
                name: "probe".into(),
                version: "0".into(),
                instance: "i".into(),
                platform: "test".into(),
                started_at: String::new(),
            },
            String::new(),
            cases
                .iter()
                .map(|(id, s)| CaseResult {
                    schema: SCHEMA.into(),
                    id: id.to_string(),
                    description: String::new(),
                    status: *s,
                    duration_ms: 5,
                    message: "m<&>".into(),
                    details: Value::Null,
                })
                .collect(),
        )
    }

    #[test]
    fn a_required_skip_fails() {
        let r = report(&[("process", Status::Pass), ("database", Status::Skip)]);
        assert!(judge(&r, &[]).is_empty());
        let p = judge(&r, &["database".into()]);
        assert_eq!(p.len(), 1);
        assert!(p[0].contains("skipped"));
        assert_eq!(judge(&r, &["cache".into()]).len(), 1);
    }

    #[test]
    fn junit_escapes_and_counts() {
        let r = report(&[("process", Status::Pass), ("database", Status::Fail)]);
        let v = Verdict {
            problems: judge(&r, &[]),
            report: Some(r),
        };
        let x = junit(&v, "kind");
        assert!(x.contains("tests=\"2\" failures=\"1\""));
        assert!(x.contains("m&lt;&amp;&gt;"));
        let none = Verdict {
            report: None,
            problems: vec!["down".into()],
        };
        assert!(junit(&none, "kind").contains("<error message=\"down\""));
    }
}
