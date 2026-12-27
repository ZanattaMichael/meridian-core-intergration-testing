//! meridian-probe: a small service that checks itself and what it depends on,
//! and answers each check as a test case in a fixed JSON schema
//! (`meridian-probe/v1`), so a pipeline can prove a deployment works.

pub mod cases;
pub mod check;
pub mod clock;
pub mod config;
pub mod http;
pub mod report;
pub mod server;
