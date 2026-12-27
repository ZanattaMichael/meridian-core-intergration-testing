//! The test cases: each one a check the service makes of itself or of a
//! service it depends on. One endpoint per case, and all of them together
//! in the report.

use crate::config::Config;
use crate::http;
use crate::report::{CaseResult, SCHEMA, Status};
use serde_json::{Value, json};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

/// How long one network check may take.
const LIMIT: Duration = Duration::from_secs(5);

/// The cases, in the order the report lists them.
pub const CASES: &[(&str, &str)] = &[
    ("process", "the service is running and says what it is"),
    (
        "config",
        "every PROBE_EXPECT_ENV_<NAME> matches the variable <NAME>",
    ),
    (
        "filesystem",
        "a file can be written, read back and removed in PROBE_DATA_DIR",
    ),
    ("dns", "every name in PROBE_DNS_NAMES resolves"),
    (
        "database",
        "PostgreSQL at PROBE_DATABASE_URL takes a write and gives it back",
    ),
    (
        "dependencies",
        "every service in PROBE_DEPENDENCIES answers with a 2xx",
    ),
];

/// What a case found, before it is timed and named.
struct Found {
    status: Status,
    message: String,
    details: Value,
}

fn found(status: Status, message: impl Into<String>, details: Value) -> Found {
    Found {
        status,
        message: message.into(),
        details,
    }
}

/// Runs one case by its id; `None` for an id that is not a case.
pub async fn run(id: &str, config: &Config, started: Instant) -> Option<CaseResult> {
    let (id, description) = CASES.iter().find(|(c, _)| *c == id)?;
    let begun = Instant::now();
    let f = match *id {
        "process" => process(config, started),
        "config" => config_case(config),
        "filesystem" => filesystem(config).await,
        "dns" => dns(config).await,
        "database" => database(config).await,
        "dependencies" => dependencies(config).await,
        _ => unreachable!("every id in CASES has a function"),
    };
    Some(CaseResult {
        schema: SCHEMA.to_string(),
        id: id.to_string(),
        description: description.to_string(),
        status: f.status,
        duration_ms: begun.elapsed().as_millis() as u64,
        message: f.message,
        details: f.details,
    })
}

/// Runs every case, one after another.
pub async fn run_all(config: &Config, started: Instant) -> Vec<CaseResult> {
    let mut out = Vec::with_capacity(CASES.len());
    for (id, _) in CASES {
        out.extend(run(id, config, started).await);
    }
    out
}

fn process(config: &Config, started: Instant) -> Found {
    found(
        Status::Pass,
        "running",
        json!({
            "pid": std::process::id(),
            "uptimeSeconds": started.elapsed().as_secs(),
            "os": std::env::consts::OS,
            "arch": std::env::consts::ARCH,
            "platform": config.platform,
            "instance": config.instance,
        }),
    )
}

fn config_case(config: &Config) -> Found {
    if config.expect_env.is_empty() {
        return found(Status::Skip, "no PROBE_EXPECT_ENV_* set", json!({}));
    }
    let mut wrong = Vec::new();
    for (name, want) in &config.expect_env {
        match config.env.get(name) {
            Some(got) if got == want => {}
            Some(_) => wrong.push(json!({"name": name, "problem": "differs"})),
            None => wrong.push(json!({"name": name, "problem": "unset"})),
        }
    }
    // Values are not reported: a variable may hold something private.
    let checked: Vec<&String> = config.expect_env.keys().collect();
    if wrong.is_empty() {
        found(
            Status::Pass,
            format!("{} variables as expected", checked.len()),
            json!({"checked": checked}),
        )
    } else {
        found(
            Status::Fail,
            format!(
                "{} of {} variables not as expected",
                wrong.len(),
                checked.len()
            ),
            json!({"checked": checked, "wrong": wrong}),
        )
    }
}

async fn filesystem(config: &Config) -> Found {
    let Some(dir) = &config.data_dir else {
        return found(Status::Skip, "PROBE_DATA_DIR is not set", json!({}));
    };
    let path = dir.join(format!(".probe-{}-{}", std::process::id(), nanos()));
    let body = format!("meridian-probe {}", nanos());
    let result = async {
        tokio::fs::write(&path, &body).await?;
        let back = tokio::fs::read_to_string(&path).await?;
        tokio::fs::remove_file(&path).await?;
        Ok::<bool, std::io::Error>(back == body)
    }
    .await;
    let details = json!({"dir": dir.display().to_string()});
    match result {
        Ok(true) => found(Status::Pass, "written, read back and removed", details),
        Ok(false) => found(Status::Fail, "read back something else", details),
        Err(e) => found(Status::Fail, e.to_string(), details),
    }
}

async fn dns(config: &Config) -> Found {
    if config.dns_names.is_empty() {
        return found(Status::Skip, "PROBE_DNS_NAMES is not set", json!({}));
    }
    let mut names = Vec::new();
    let mut failed = 0;
    for name in &config.dns_names {
        let res = tokio::time::timeout(LIMIT, tokio::net::lookup_host((name.as_str(), 0))).await;
        match res {
            Ok(Ok(addrs)) => {
                let addrs: Vec<String> = addrs.map(|a| a.ip().to_string()).collect();
                names.push(json!({"name": name, "addresses": addrs}));
            }
            Ok(Err(e)) => {
                failed += 1;
                names.push(json!({"name": name, "error": e.to_string()}));
            }
            Err(_) => {
                failed += 1;
                names.push(json!({"name": name, "error": "timed out"}));
            }
        }
    }
    let status = if failed == 0 {
        Status::Pass
    } else {
        Status::Fail
    };
    found(
        status,
        format!(
            "{} of {} names resolved",
            config.dns_names.len() - failed,
            config.dns_names.len()
        ),
        json!({"names": names}),
    )
}

async fn database(config: &Config) -> Found {
    let Some(url) = &config.database_url else {
        return found(Status::Skip, "PROBE_DATABASE_URL is not set", json!({}));
    };
    let mut pg: tokio_postgres::Config = match url.parse() {
        Ok(pg) => pg,
        Err(_) => {
            return found(
                Status::Fail,
                "PROBE_DATABASE_URL is not a PostgreSQL connection string",
                json!({}),
            );
        }
    };
    if let Some(password) = &config.database_password {
        pg.password(password.as_bytes());
    }
    match tokio::time::timeout(LIMIT * 2, roundtrip(&pg)).await {
        Ok(Ok(details)) => found(
            Status::Pass,
            "a row was written, read back and removed",
            details,
        ),
        Ok(Err(e)) => found(Status::Fail, e, json!({})),
        Err(_) => found(
            Status::Fail,
            "the database did not answer in time",
            json!({}),
        ),
    }
}

async fn roundtrip(pg: &tokio_postgres::Config) -> Result<Value, String> {
    let connected = Instant::now();
    let (client, connection) = pg
        .connect(tokio_postgres::NoTls)
        .await
        // The error text can name the host, never the password.
        .map_err(|e| format!("could not connect: {e}"))?;
    let connect_ms = connected.elapsed().as_millis() as u64;
    let task = tokio::spawn(connection);
    let result = async {
        client
            .batch_execute(
                "CREATE TABLE IF NOT EXISTS probe_checks (id TEXT PRIMARY KEY, written_at BIGINT NOT NULL)",
            )
            .await?;
        let id = format!("{}-{}", std::process::id(), nanos());
        let at = nanos() as i64;
        client
            .execute("INSERT INTO probe_checks (id, written_at) VALUES ($1, $2)", &[&id, &at])
            .await?;
        let row = client
            .query_one("SELECT written_at FROM probe_checks WHERE id = $1", &[&id])
            .await?;
        let back: i64 = row.get(0);
        client
            .execute("DELETE FROM probe_checks WHERE id = $1", &[&id])
            .await?;
        let version: String = client.query_one("SHOW server_version", &[]).await?.get(0);
        Ok::<(bool, String), tokio_postgres::Error>((back == at, version))
    }
    .await;
    drop(client);
    task.abort();
    match result {
        Ok((true, version)) => Ok(json!({"serverVersion": version, "connectMs": connect_ms})),
        Ok((false, _)) => Err("read back a different row".into()),
        Err(e) => Err(format!("query failed: {e}")),
    }
}

async fn dependencies(config: &Config) -> Found {
    if config.dependencies.is_empty() {
        return found(Status::Skip, "PROBE_DEPENDENCIES is not set", json!({}));
    }
    let mut seen = Vec::new();
    let mut failed = 0;
    for (name, url) in &config.dependencies {
        match http::get(url, LIMIT).await {
            Ok(r) if (200..300).contains(&r.status) => {
                seen.push(json!({"name": name, "url": url, "httpStatus": r.status}));
            }
            Ok(r) => {
                failed += 1;
                seen.push(json!({"name": name, "url": url, "httpStatus": r.status}));
            }
            Err(e) => {
                failed += 1;
                seen.push(json!({"name": name, "url": url, "error": e}));
            }
        }
    }
    let total = config.dependencies.len();
    let status = if failed == 0 {
        Status::Pass
    } else {
        Status::Fail
    };
    found(
        status,
        format!("{} of {total} services answered", total - failed),
        json!({"services": seen}),
    )
}

fn nanos() -> u128 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_nanos())
        .unwrap_or(0)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn cfg(pairs: &[(&str, &str)]) -> Config {
        Config::from_vars(pairs.iter().map(|(k, v)| (k.to_string(), v.to_string())))
    }

    #[tokio::test]
    async fn unconfigured_cases_skip() {
        let results = run_all(&cfg(&[]), Instant::now()).await;
        assert_eq!(results.len(), CASES.len());
        for r in &results {
            let want = if r.id == "process" {
                Status::Pass
            } else {
                Status::Skip
            };
            assert_eq!(r.status, want, "{}", r.id);
        }
    }

    #[tokio::test]
    async fn config_compares_without_reporting_values() {
        let c = cfg(&[
            ("TIER", "web"),
            ("PROBE_EXPECT_ENV_TIER", "web"),
            ("PROBE_EXPECT_ENV_REGION", "eu"),
        ]);
        let r = run("config", &c, Instant::now()).await.unwrap();
        assert_eq!(r.status, Status::Fail);
        let text = r.details.to_string();
        assert!(
            text.contains("REGION") && !text.contains("\"web\""),
            "{text}"
        );
    }

    #[tokio::test]
    async fn filesystem_round_trip() {
        let dir = std::env::temp_dir();
        let c = cfg(&[("PROBE_DATA_DIR", dir.to_str().unwrap())]);
        let r = run("filesystem", &c, Instant::now()).await.unwrap();
        assert_eq!(r.status, Status::Pass, "{}", r.message);
        let missing = cfg(&[("PROBE_DATA_DIR", "/nonexistent/probe")]);
        let r = run("filesystem", &missing, Instant::now()).await.unwrap();
        assert_eq!(r.status, Status::Fail);
    }

    #[tokio::test]
    async fn dns_and_unknown_case() {
        let c = cfg(&[("PROBE_DNS_NAMES", "localhost")]);
        let r = run("dns", &c, Instant::now()).await.unwrap();
        assert_eq!(r.status, Status::Pass, "{}", r.message);
        assert!(run("nope", &c, Instant::now()).await.is_none());
    }

    #[tokio::test]
    async fn database_that_is_not_there_fails() {
        let c = cfg(&[(
            "PROBE_DATABASE_URL",
            "host=127.0.0.1 port=1 user=x password=hunter2",
        )]);
        let r = run("database", &c, Instant::now()).await.unwrap();
        assert_eq!(r.status, Status::Fail);
        assert!(!r.message.contains("hunter2") && !r.details.to_string().contains("hunter2"));
    }

    #[tokio::test]
    async fn database_password_kept_apart_is_used_and_never_reported() {
        let c = cfg(&[
            ("PROBE_DATABASE_URL", "host=127.0.0.1 port=1 user=x"),
            ("PROBE_DATABASE_PASSWORD", "hunter2"),
        ]);
        assert_eq!(c.database_password.as_deref(), Some("hunter2"));
        let r = run("database", &c, Instant::now()).await.unwrap();
        assert_eq!(r.status, Status::Fail);
        assert!(!r.message.contains("hunter2") && !r.details.to_string().contains("hunter2"));
    }

    #[tokio::test]
    async fn database_url_that_does_not_parse_fails() {
        let c = cfg(&[("PROBE_DATABASE_URL", "postgres://[::1")]);
        let r = run("database", &c, Instant::now()).await.unwrap();
        assert_eq!(r.status, Status::Fail);
    }

    #[tokio::test]
    async fn dependency_that_is_not_there_fails() {
        let c = cfg(&[("PROBE_DEPENDENCIES", "gone=http://127.0.0.1:1/")]);
        let r = run("dependencies", &c, Instant::now()).await.unwrap();
        assert_eq!(r.status, Status::Fail);
    }
}
