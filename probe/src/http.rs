//! A minimal HTTP/1.1 GET client for plain `http://` URLs.
//!
//! The probe talks only to services on the same private network, so it needs
//! no TLS and no redirects. Keeping the client this small keeps the binary
//! small and its dependencies few.

use std::time::Duration;
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::net::TcpStream;
use tokio::time::timeout;

/// What a GET came back with.
#[derive(Debug)]
pub struct Response {
    pub status: u16,
    pub body: String,
}

/// The parts of an `http://host[:port][/path]` URL.
#[derive(Debug, PartialEq, Eq)]
pub struct Url {
    pub host: String,
    pub port: u16,
    pub path: String,
}

pub fn parse_url(url: &str) -> Result<Url, String> {
    let rest = url
        .strip_prefix("http://")
        .ok_or_else(|| format!("{url}: only http:// URLs are supported"))?;
    let (authority, path) = match rest.find('/') {
        Some(i) => (&rest[..i], rest[i..].to_string()),
        None => (rest, "/".to_string()),
    };
    if authority.is_empty() {
        return Err(format!("{url}: no host"));
    }
    let (host, port) = match authority.rsplit_once(':') {
        Some((h, p)) => {
            let port = p
                .parse::<u16>()
                .map_err(|_| format!("{url}: bad port {p:?}"))?;
            (h.to_string(), port)
        }
        _ => (authority.to_string(), 80),
    };
    Ok(Url { host, port, path })
}

/// GETs the URL, giving up after `limit`.
pub async fn get(url: &str, limit: Duration) -> Result<Response, String> {
    let u = parse_url(url)?;
    timeout(limit, fetch(&u))
        .await
        .map_err(|_| format!("{url}: no answer within {}s", limit.as_secs()))?
        .map_err(|e| format!("{url}: {e}"))
}

async fn fetch(u: &Url) -> std::io::Result<Response> {
    let mut stream = TcpStream::connect((u.host.as_str(), u.port)).await?;
    let request = format!(
        "GET {} HTTP/1.1\r\nHost: {}\r\nUser-Agent: meridian-probe\r\nAccept: application/json\r\nConnection: close\r\n\r\n",
        u.path, u.host
    );
    stream.write_all(request.as_bytes()).await?;
    let mut raw = Vec::new();
    stream.read_to_end(&mut raw).await?;
    parse_response(&raw).map_err(|e| std::io::Error::new(std::io::ErrorKind::InvalidData, e))
}

fn parse_response(raw: &[u8]) -> Result<Response, String> {
    let text = String::from_utf8_lossy(raw);
    let (head, body) = text
        .split_once("\r\n\r\n")
        .ok_or("the answer has no end of headers")?;
    let status_line = head.lines().next().unwrap_or_default();
    let status = status_line
        .split_whitespace()
        .nth(1)
        .and_then(|s| s.parse::<u16>().ok())
        .ok_or_else(|| format!("bad status line {status_line:?}"))?;
    let chunked = head.lines().any(|l| {
        let l = l.to_ascii_lowercase();
        l.starts_with("transfer-encoding:") && l.contains("chunked")
    });
    let body = if chunked {
        dechunk(body)?
    } else {
        body.to_string()
    };
    Ok(Response { status, body })
}

fn dechunk(mut body: &str) -> Result<String, String> {
    let mut out = String::new();
    loop {
        let (size, rest) = body.split_once("\r\n").ok_or("bad chunk")?;
        let size = usize::from_str_radix(size.split(';').next().unwrap_or("").trim(), 16)
            .map_err(|_| "bad chunk size")?;
        if size == 0 {
            return Ok(out);
        }
        if rest.len() < size {
            return Err("short chunk".into());
        }
        out.push_str(&rest[..size]);
        body = rest[size..].strip_prefix("\r\n").unwrap_or(&rest[size..]);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn urls() {
        assert_eq!(
            parse_url("http://db:8080/v1/report").unwrap(),
            Url {
                host: "db".into(),
                port: 8080,
                path: "/v1/report".into()
            }
        );
        assert_eq!(parse_url("http://10.0.0.4").unwrap().port, 80);
        assert!(parse_url("https://x").is_err());
        assert!(parse_url("http://x:notaport/").is_err());
    }

    #[test]
    fn responses() {
        let r = parse_response(b"HTTP/1.1 503 Service Unavailable\r\nA: b\r\n\r\n{}").unwrap();
        assert_eq!((r.status, r.body.as_str()), (503, "{}"));
        let r = parse_response(
            b"HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n3\r\nabc\r\n2\r\nde\r\n0\r\n\r\n",
        )
        .unwrap();
        assert_eq!(r.body, "abcde");
    }
}
