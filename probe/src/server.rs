//! The HTTP endpoints.
//!
//! | Path | Answers |
//! |---|---|
//! | `GET /healthz` | `200 ok` while the process runs |
//! | `GET /readyz` | the `database` case: `200` on pass or skip, `503` otherwise |
//! | `GET /v1/cases` | the case ids and what each checks |
//! | `GET /v1/cases/{id}` | one case result: `200` on pass or skip, `503` on fail or error, `404` for no such case |
//! | `GET /v1/report` | every case, as a report: `200` when it passes, `503` otherwise |
//! | `GET /v1/schema` | the JSON Schema the report and case results follow |

use crate::cases::{self, CASES};
use crate::clock;
use crate::config::Config;
use crate::report::{Report, SCHEMA, Service};
use axum::extract::{Path, State};
use axum::http::StatusCode;
use axum::response::{IntoResponse, Response};
use axum::routing::get;
use axum::{Json, Router};
use serde_json::json;
use std::sync::Arc;
use std::time::Instant;

/// The JSON Schema, kept at the root of the repository and built in.
pub const SCHEMA_JSON: &str = include_str!("../../schemas/probe-report.schema.json");

pub struct AppState {
    pub config: Config,
    pub started: Instant,
    pub started_at: String,
}

impl AppState {
    pub fn new(config: Config) -> Arc<AppState> {
        Arc::new(AppState {
            config,
            started: Instant::now(),
            started_at: clock::now(),
        })
    }

    pub fn service(&self) -> Service {
        Service {
            name: self.config.service_name.clone(),
            version: env!("CARGO_PKG_VERSION").to_string(),
            instance: self.config.instance.clone(),
            platform: self.config.platform.clone(),
            started_at: self.started_at.clone(),
        }
    }
}

pub fn router(state: Arc<AppState>) -> Router {
    Router::new()
        .route("/healthz", get(|| async { "ok" }))
        .route("/readyz", get(ready))
        .route("/v1/cases", get(list))
        .route("/v1/cases/{id}", get(one))
        .route("/v1/report", get(report))
        .route(
            "/v1/schema",
            get(|| async {
                (
                    [(axum::http::header::CONTENT_TYPE, "application/schema+json")],
                    SCHEMA_JSON,
                )
            }),
        )
        .with_state(state)
}

fn code(ok: bool) -> StatusCode {
    if ok {
        StatusCode::OK
    } else {
        StatusCode::SERVICE_UNAVAILABLE
    }
}

async fn ready(State(s): State<Arc<AppState>>) -> Response {
    let r = cases::run("database", &s.config, s.started)
        .await
        .expect("database is a case");
    (code(r.status.is_ok()), Json(r)).into_response()
}

async fn list() -> Json<serde_json::Value> {
    let cases: Vec<_> = CASES
        .iter()
        .map(|(id, d)| json!({"id": id, "description": d, "path": format!("/v1/cases/{id}")}))
        .collect();
    Json(json!({"schema": SCHEMA, "cases": cases}))
}

async fn one(State(s): State<Arc<AppState>>, Path(id): Path<String>) -> Response {
    match cases::run(&id, &s.config, s.started).await {
        Some(r) => (code(r.status.is_ok()), Json(r)).into_response(),
        None => (
            StatusCode::NOT_FOUND,
            Json(json!({"schema": SCHEMA, "error": format!("no case {id:?}")})),
        )
            .into_response(),
    }
}

async fn report(State(s): State<Arc<AppState>>) -> Response {
    let results = cases::run_all(&s.config, s.started).await;
    let r = Report::new(s.service(), clock::now(), results);
    (code(r.status.is_ok()), Json(r)).into_response()
}
