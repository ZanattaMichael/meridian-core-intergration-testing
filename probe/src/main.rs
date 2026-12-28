use meridian_probe::check::{self, CheckArgs};
use meridian_probe::config::Config;
use meridian_probe::server::{self, AppState, SCHEMA_JSON};
use std::process::ExitCode;
use std::time::Duration;

const USAGE: &str = "\
meridian-probe: a service that checks itself and reports each check as a test case

Usage:
  meridian-probe serve                 serve the endpoints (settings from PROBE_* variables)
  meridian-probe check --url URL [--require CASE]... [--wait SECONDS] [--junit FILE] [--out FILE] [--pass-marker FILE] [--suite NAME]
                                       fetch URL/v1/report and exit 0 only if it passes
  meridian-probe report --url URL [--wait SECONDS]
                                       print URL/v1/report as JSON, whatever its cases say;
                                       exit 0 when a report came back (for Meridian's
                                       verify.endpoints, through kubectl exec, ssh and the like)
  meridian-probe schema                print the JSON Schema of the report
  meridian-probe version               print the version
";

#[tokio::main]
async fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().skip(1).collect();
    match args.first().map(String::as_str) {
        Some("serve") => serve().await,
        Some("check") => match parse_check(&args[1..]) {
            Ok((a, suite)) => run_check(a, suite).await,
            Err(e) => {
                eprintln!("meridian-probe check: {e}\n\n{USAGE}");
                ExitCode::from(2)
            }
        },
        Some("report") => match parse_report(&args[1..]) {
            Ok((url, wait)) => run_report(&url, wait).await,
            Err(e) => {
                eprintln!("meridian-probe report: {e}\n\n{USAGE}");
                ExitCode::from(2)
            }
        },
        Some("schema") => {
            print!("{SCHEMA_JSON}");
            ExitCode::SUCCESS
        }
        Some("version") | Some("--version") => {
            println!("meridian-probe {}", env!("CARGO_PKG_VERSION"));
            ExitCode::SUCCESS
        }
        Some("help") | Some("--help") | Some("-h") => {
            print!("{USAGE}");
            ExitCode::SUCCESS
        }
        _ => {
            eprint!("{USAGE}");
            ExitCode::from(2)
        }
    }
}

async fn serve() -> ExitCode {
    let config = Config::from_env();
    let listen = config.listen.clone();
    let app = server::router(AppState::new(config));
    let listener = match tokio::net::TcpListener::bind(&listen).await {
        Ok(l) => l,
        Err(e) => {
            eprintln!("meridian-probe: could not listen on {listen}: {e}");
            return ExitCode::FAILURE;
        }
    };
    eprintln!(
        "meridian-probe {} listening on {listen}",
        env!("CARGO_PKG_VERSION")
    );
    let shutdown = async {
        let ctrl_c = tokio::signal::ctrl_c();
        #[cfg(unix)]
        {
            let mut term =
                tokio::signal::unix::signal(tokio::signal::unix::SignalKind::terminate())
                    .expect("SIGTERM handler");
            tokio::select! { _ = ctrl_c => {}, _ = term.recv() => {} }
        }
        #[cfg(not(unix))]
        {
            let _ = ctrl_c.await;
        }
    };
    match axum::serve(listener, app)
        .with_graceful_shutdown(shutdown)
        .await
    {
        Ok(()) => ExitCode::SUCCESS,
        Err(e) => {
            eprintln!("meridian-probe: {e}");
            ExitCode::FAILURE
        }
    }
}

fn parse_check(args: &[String]) -> Result<(CheckArgs, String), String> {
    let mut a = CheckArgs {
        url: String::new(),
        require: Vec::new(),
        wait: Duration::from_secs(0),
        junit: None,
        out: None,
        pass_marker: None,
    };
    let mut suite = String::from("meridian-probe");
    let mut it = args.iter();
    while let Some(flag) = it.next() {
        let mut value = || it.next().cloned().ok_or(format!("{flag} needs a value"));
        match flag.as_str() {
            "--url" => a.url = value()?,
            "--require" => a
                .require
                .extend(value()?.split(',').map(|s| s.trim().to_string())),
            "--wait" => {
                let v = value()?;
                a.wait = Duration::from_secs(
                    v.trim_end_matches('s')
                        .parse()
                        .map_err(|_| format!("--wait {v}: seconds"))?,
                )
            }
            "--junit" => a.junit = Some(value()?),
            "--out" => a.out = Some(value()?),
            "--pass-marker" => a.pass_marker = Some(value()?),
            "--suite" => suite = value()?,
            other => return Err(format!("unknown argument {other}")),
        }
    }
    if a.url.is_empty() {
        return Err("--url is required".into());
    }
    Ok((a, suite))
}

fn parse_report(args: &[String]) -> Result<(String, Duration), String> {
    let mut url = String::new();
    let mut wait = Duration::from_secs(0);
    let mut it = args.iter();
    while let Some(flag) = it.next() {
        let mut value = || it.next().cloned().ok_or(format!("{flag} needs a value"));
        match flag.as_str() {
            "--url" => url = value()?,
            "--wait" => {
                let v = value()?;
                wait = Duration::from_secs(
                    v.trim_end_matches('s')
                        .parse()
                        .map_err(|_| format!("--wait {v}: seconds"))?,
                )
            }
            other => return Err(format!("unknown argument {other}")),
        }
    }
    if url.is_empty() {
        return Err("--url is required".into());
    }
    Ok((url, wait))
}

async fn run_report(url: &str, wait: Duration) -> ExitCode {
    match check::fetch_report(url, wait).await {
        Ok(body) => {
            println!("{body}");
            ExitCode::SUCCESS
        }
        Err(e) => {
            eprintln!("meridian-probe report: {e}");
            ExitCode::FAILURE
        }
    }
}

async fn run_check(args: CheckArgs, suite: String) -> ExitCode {
    let verdict = check::check(&args).await;
    if let Some(r) = &verdict.report {
        println!(
            "{} {} on {} ({}): {} of {} cases passed, {} skipped",
            r.service.name,
            r.service.version,
            r.service.instance,
            r.service.platform,
            r.summary.pass,
            r.summary.total,
            r.summary.skip
        );
        for c in &r.cases {
            println!(
                "  {:<6} {:<13} {}",
                format!("{:?}", c.status).to_lowercase(),
                c.id,
                c.message
            );
        }
        if let Some(path) = &args.out {
            if let Err(e) =
                std::fs::write(path, serde_json::to_string_pretty(r).unwrap_or_default())
            {
                eprintln!("could not write {path}: {e}");
            }
        }
    }
    if let Some(path) = &args.junit {
        if let Err(e) = std::fs::write(path, check::junit(&verdict, &suite)) {
            eprintln!("could not write {path}: {e}");
        }
    }
    for p in &verdict.problems {
        println!("FAIL {p}");
    }
    if verdict.passed() {
        if let Some(path) = &args.pass_marker {
            if let Err(e) = std::fs::write(path, format!("{}\n", meridian_probe::clock::now())) {
                eprintln!("could not write {path}: {e}");
                return ExitCode::FAILURE;
            }
        }
        println!("ok");
        ExitCode::SUCCESS
    } else {
        ExitCode::FAILURE
    }
}
