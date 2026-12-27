//! The endpoints, through the router, with no network.
//!
//! Set PROBE_TEST_DATABASE_URL to a PostgreSQL database to run the database
//! case against a real server (CI does, with a postgres service container).

use axum::body::Body;
use axum::http::{Request, StatusCode};
use http_body_util::BodyExt;
use meridian_probe::config::Config;
use meridian_probe::report::{CaseResult, Report, Status};
use meridian_probe::server::{AppState, SCHEMA_JSON, router};
use tower::ServiceExt;

fn app(pairs: &[(&str, &str)]) -> axum::Router {
    let config = Config::from_vars(pairs.iter().map(|(k, v)| (k.to_string(), v.to_string())));
    router(AppState::new(config))
}

async fn get(app: axum::Router, path: &str) -> (StatusCode, String) {
    let resp = app
        .oneshot(Request::get(path).body(Body::empty()).unwrap())
        .await
        .unwrap();
    let status = resp.status();
    let body = resp.into_body().collect().await.unwrap().to_bytes();
    (status, String::from_utf8(body.to_vec()).unwrap())
}

#[tokio::test]
async fn an_unconfigured_probe_passes_with_skips() {
    let (status, body) = get(app(&[("PROBE_PLATFORM", "test")]), "/v1/report").await;
    assert_eq!(status, StatusCode::OK);
    let r: Report = serde_json::from_str(&body).unwrap();
    assert_eq!(r.schema, "meridian-probe/v1");
    assert_eq!(r.status, Status::Pass);
    assert_eq!(r.service.platform, "test");
    assert_eq!(r.summary.pass, 1);
}

#[tokio::test]
async fn a_failing_case_is_503() {
    let a = app(&[("PROBE_DEPENDENCIES", "gone=http://127.0.0.1:1/")]);
    let (status, body) = get(a.clone(), "/v1/cases/dependencies").await;
    assert_eq!(status, StatusCode::SERVICE_UNAVAILABLE);
    let c: CaseResult = serde_json::from_str(&body).unwrap();
    assert_eq!(c.status, Status::Fail);
    let (status, _) = get(a, "/v1/report").await;
    assert_eq!(status, StatusCode::SERVICE_UNAVAILABLE);
}

#[tokio::test]
async fn listing_health_schema_and_unknown() {
    let (s, body) = get(app(&[]), "/v1/cases").await;
    assert_eq!(s, StatusCode::OK);
    assert!(body.contains("\"database\""));
    assert_eq!(
        get(app(&[]), "/healthz").await,
        (StatusCode::OK, "ok".into())
    );
    let (s, body) = get(app(&[]), "/v1/schema").await;
    assert_eq!(s, StatusCode::OK);
    assert_eq!(body, SCHEMA_JSON);
    assert_eq!(
        get(app(&[]), "/v1/cases/nope").await.0,
        StatusCode::NOT_FOUND
    );
    assert_eq!(get(app(&[]), "/readyz").await.0, StatusCode::OK);
}

#[tokio::test]
async fn a_real_database() {
    let Ok(url) = std::env::var("PROBE_TEST_DATABASE_URL") else {
        eprintln!("PROBE_TEST_DATABASE_URL is not set; skipped");
        return;
    };
    let (status, body) = get(app(&[("PROBE_DATABASE_URL", &url)]), "/v1/cases/database").await;
    assert_eq!(status, StatusCode::OK, "{body}");
    let c: CaseResult = serde_json::from_str(&body).unwrap();
    assert!(c.details["serverVersion"].is_string());
    assert!(!body.contains(&url));
}
