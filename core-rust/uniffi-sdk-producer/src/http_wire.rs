//! Bounded HTTP/1.1 URL parser, header sanitizer, and framing reader (`Content-Length` + chunked).

use std::io::{ErrorKind, Read, Write};
use std::net::{Ipv6Addr, TcpStream};
use std::time::{Duration, Instant};

use nav_engine::NavError;

const MAX_HTTP_HEADER_BYTES: usize = 16 * 1024;
const MAX_HTTP_RESP_BYTES: usize = 1024 * 1024;

pub(crate) struct ParsedHttpUrl {
    pub connect_host: String,
    pub host_header: String,
    pub port: u16,
    pub path_prefix: String,
    pub query_suffix: String,
}

pub(crate) fn parse_http_url(base: &str) -> Option<ParsedHttpUrl> {
    if base.bytes().any(|b| b.is_ascii_control()) {
        return None;
    }
    let trimmed = base.trim_matches(' ');
    if !trimmed
        .get(..7)
        .is_some_and(|s| s.eq_ignore_ascii_case("http://"))
    {
        return None;
    }
    let rest = trimmed[7..].split('#').next()?;
    let (before_query, query_part) = match rest.split_once('?') {
        Some((b, q)) => (b, Some(q)),
        None => (rest, None),
    };
    let (authority, path_prefix) = match before_query.find('/') {
        Some(idx) => (&before_query[..idx], &before_query[idx..]),
        None => (before_query, ""),
    };
    let bad_chars = |s: &str| s.chars().any(|c| !c.is_ascii() || c.is_ascii_control() || c == ' ');
    if authority.is_empty()
        || authority.contains('@')
        || bad_chars(authority)
        || bad_chars(path_prefix)
        || query_part.is_some_and(bad_chars)
    {
        return None;
    }

    let parse_port = |s: &str| -> Option<u16> {
        if s.is_empty() || !s.bytes().all(|b| b.is_ascii_digit()) {
            return None;
        }
        s.parse::<u16>().ok().filter(|&p| p > 0)
    };
    let (connect_host, host_header, port) = if let Some(after_open) = authority.strip_prefix('[') {
        let (v6, tail) = after_open.split_once(']')?;
        let parsed_v6: Ipv6Addr = v6.parse().ok()?;
        let port = if tail.is_empty() {
            80
        } else {
            parse_port(tail.strip_prefix(':')?)?
        };
        let v6_str = parsed_v6.to_string();
        (v6_str.clone(), format!("[{v6_str}]:{port}"), port)
    } else if let Some((h, p)) = authority.rsplit_once(':') {
        if h.is_empty() || h.contains(':') || h.contains('[') || h.contains(']') {
            return None;
        }
        let port = parse_port(p)?;
        (h.to_owned(), format!("{h}:{port}"), port)
    } else {
        if authority.contains('[') || authority.contains(']') {
            return None;
        }
        (authority.to_owned(), format!("{authority}:80"), 80)
    };

    let clean_prefix = path_prefix.trim_end_matches('/').to_owned();
    let query_suffix = query_part
        .filter(|q| !q.is_empty())
        .map_or_else(String::new, |q| format!("?{q}"));
    Some(ParsedHttpUrl {
        connect_host,
        host_header,
        port,
        path_prefix: clean_prefix,
        query_suffix,
    })
}

pub(crate) fn sanitize_header_val(raw: &str) -> String {
    raw.chars()
        .filter(|&c| c.is_ascii() && !c.is_ascii_control())
        .collect()
}

pub(crate) fn map_io_err(err: std::io::Error) -> NavError {
    if matches!(err.kind(), ErrorKind::TimedOut | ErrorKind::WouldBlock) {
        NavError::NetTimeout
    } else {
        NavError::NetTlsOrHttpError
    }
}

pub(crate) fn remaining_timeout(deadline: Instant) -> Result<Duration, NavError> {
    match deadline.checked_duration_since(Instant::now()) {
        Some(rem) if !rem.is_zero() => Ok(rem),
        _ => Err(NavError::NetTimeout),
    }
}

pub(crate) fn write_all_deadline(
    stream: &mut TcpStream,
    mut data: &[u8],
    deadline: Instant,
) -> Result<(), NavError> {
    while !data.is_empty() {
        let rem = remaining_timeout(deadline)?;
        let _ = stream.set_write_timeout(Some(rem));
        match stream.write(data) {
            Ok(0) => return Err(NavError::NetTlsOrHttpError),
            Ok(n) => data = &data[n..],
            Err(e) if e.kind() == ErrorKind::Interrupted => continue,
            Err(e) => return Err(map_io_err(e)),
        }
    }
    Ok(())
}

fn read_some(stream: &mut TcpStream, buf: &mut [u8], deadline: Instant) -> Result<usize, NavError> {
    loop {
        let rem = remaining_timeout(deadline)?;
        let _ = stream.set_read_timeout(Some(rem));
        match stream.read(buf) {
            Ok(n) => return Ok(n),
            Err(e) if e.kind() == ErrorKind::Interrupted => continue,
            Err(e) => return Err(map_io_err(e)),
        }
    }
}

enum ChunkDecode {
    Incomplete,
    Complete(Vec<u8>),
    Invalid,
}

fn try_decode_chunked(raw: &[u8]) -> ChunkDecode {
    let mut out = Vec::new();
    let mut pos = 0usize;
    loop {
        let Some(line_end) = raw[pos..].windows(2).position(|w| w == b"\r\n") else {
            return ChunkDecode::Incomplete;
        };
        let Ok(size_str) = std::str::from_utf8(&raw[pos..pos + line_end]) else {
            return ChunkDecode::Invalid;
        };
        let hex_part = size_str.split(';').next().unwrap_or("").trim();
        if hex_part.is_empty() || !hex_part.bytes().all(|b| b.is_ascii_hexdigit()) {
            return ChunkDecode::Invalid;
        }
        let Ok(size) = usize::from_str_radix(hex_part, 16) else {
            return ChunkDecode::Invalid;
        };
        let Some(data_start) = pos.checked_add(line_end).and_then(|v| v.checked_add(2)) else {
            return ChunkDecode::Invalid;
        };
        if size == 0 {
            let rest = &raw[data_start..];
            return if rest.starts_with(b"\r\n") || rest.windows(4).any(|w| w == b"\r\n\r\n") {
                ChunkDecode::Complete(out)
            } else {
                ChunkDecode::Incomplete
            };
        }
        let Some(chunk_end) = data_start.checked_add(size) else {
            return ChunkDecode::Invalid;
        };
        let Some(next_pos) = chunk_end.checked_add(2) else {
            return ChunkDecode::Invalid;
        };
        if out.len().saturating_add(size) > MAX_HTTP_RESP_BYTES {
            return ChunkDecode::Invalid;
        }
        if next_pos > raw.len() {
            return ChunkDecode::Incomplete;
        }
        if &raw[chunk_end..next_pos] != b"\r\n" {
            return ChunkDecode::Invalid;
        }
        out.extend_from_slice(&raw[data_start..chunk_end]);
        pos = next_pos;
    }
}

fn parse_content_length(head_str: &str) -> Result<Option<usize>, NavError> {
    let mut found: Option<usize> = None;
    for line in head_str.lines().skip(1) {
        if let Some((name, val)) = line.split_once(':') {
            if name.trim().eq_ignore_ascii_case("content-length") {
                let raw_val = val.trim();
                if raw_val.is_empty() || !raw_val.bytes().all(|b| b.is_ascii_digit()) {
                    return Err(NavError::NetTlsOrHttpError);
                }
                let parsed = raw_val
                    .parse::<usize>()
                    .map_err(|_| NavError::NetTlsOrHttpError)?;
                if parsed > MAX_HTTP_RESP_BYTES || found.is_some_and(|prev| prev != parsed) {
                    return Err(NavError::NetTlsOrHttpError);
                }
                found = Some(parsed);
            }
        }
    }
    Ok(found)
}

fn parse_transfer_encoding_chunked(head_str: &str) -> Result<bool, NavError> {
    let mut codings: Vec<String> = Vec::new();
    let mut saw_header = false;
    for line in head_str.lines().skip(1) {
        if let Some((name, val)) = line.split_once(':') {
            if name.trim().eq_ignore_ascii_case("transfer-encoding") {
                saw_header = true;
                for part in val.split(',') {
                    let tok = part.trim();
                    if !tok.is_empty() {
                        codings.push(tok.to_ascii_lowercase());
                    }
                }
            }
        }
    }
    if !saw_header {
        return Ok(false);
    }
    if codings.len() == 1 && codings[0] == "chunked" {
        Ok(true)
    } else {
        Err(NavError::NetTlsOrHttpError)
    }
}

pub(crate) fn read_http_response(
    stream: &mut TcpStream,
    deadline: Instant,
) -> Result<(u16, Vec<u8>), NavError> {
    let mut raw = Vec::new();
    let mut buf = [0u8; 4096];
    let split = loop {
        if let Some(pos) = raw.windows(4).position(|w| w == b"\r\n\r\n") {
            if pos > MAX_HTTP_HEADER_BYTES {
                return Err(NavError::NetTlsOrHttpError);
            }
            break pos;
        }
        if raw.len() >= MAX_HTTP_HEADER_BYTES {
            return Err(NavError::NetTlsOrHttpError);
        }
        let n = read_some(stream, &mut buf, deadline)?;
        if n == 0 {
            return Err(NavError::NetTlsOrHttpError);
        }
        raw.extend_from_slice(&buf[..n]);
    };

    let head_str = std::str::from_utf8(&raw[..split]).map_err(|_| NavError::NetTlsOrHttpError)?;
    let status_line = head_str.lines().next().ok_or(NavError::NetTlsOrHttpError)?;
    let mut parts = status_line.split(' ');
    let version = parts.next().ok_or(NavError::NetTlsOrHttpError)?;
    let code_str = parts.next().ok_or(NavError::NetTlsOrHttpError)?;
    if !version.starts_with("HTTP/1.")
        || version.len() != 8
        || !version.as_bytes()[7].is_ascii_digit()
        || code_str.len() != 3
        || !code_str.bytes().all(|b| b.is_ascii_digit())
    {
        return Err(NavError::NetTlsOrHttpError);
    }
    let status_code = code_str.parse::<u16>().map_err(|_| NavError::NetTlsOrHttpError)?;
    if !(100..=599).contains(&status_code) {
        return Err(NavError::NetTlsOrHttpError);
    }
    if status_code != 200 {
        return Ok((status_code, Vec::new()));
    }

    let body_start = split + 4;
    let is_chunked = parse_transfer_encoding_chunked(head_str)?;
    let content_len = parse_content_length(head_str)?;
    if is_chunked && content_len.is_some() {
        return Err(NavError::NetTlsOrHttpError);
    }
    if is_chunked {
        loop {
            match try_decode_chunked(&raw[body_start..]) {
                ChunkDecode::Complete(body) => return Ok((status_code, body)),
                ChunkDecode::Invalid => return Err(NavError::NetTlsOrHttpError),
                ChunkDecode::Incomplete => {
                    if raw.len().saturating_sub(body_start) > MAX_HTTP_RESP_BYTES + 4096 {
                        return Err(NavError::NetTlsOrHttpError);
                    }
                    let n = read_some(stream, &mut buf, deadline)?;
                    if n == 0 {
                        return Err(NavError::NetTlsOrHttpError);
                    }
                    raw.extend_from_slice(&buf[..n]);
                }
            }
        }
    }

    if let Some(content_len) = content_len {
        let target_len = body_start
            .checked_add(content_len)
            .ok_or(NavError::NetTlsOrHttpError)?;
        while raw.len() < target_len {
            let n = read_some(stream, &mut buf, deadline)?;
            if n == 0 {
                return Err(NavError::NetTlsOrHttpError);
            }
            raw.extend_from_slice(&buf[..n]);
        }
        return Ok((status_code, raw[body_start..target_len].to_vec()));
    }

    loop {
        let body_len = raw.len().saturating_sub(body_start);
        if body_len > MAX_HTTP_RESP_BYTES {
            return Err(NavError::NetTlsOrHttpError);
        }
        let n = read_some(stream, &mut buf, deadline)?;
        if n == 0 {
            break;
        }
        if body_len.saturating_add(n) > MAX_HTTP_RESP_BYTES {
            return Err(NavError::NetTlsOrHttpError);
        }
        raw.extend_from_slice(&buf[..n]);
    }
    Ok((status_code, raw[body_start..].to_vec()))
}

#[cfg(test)]
mod tests {
    use super::parse_http_url;

    #[test]
    fn parse_http_url_validates_ipv6_empty_host_port_and_ascii() {
        let v6 = parse_http_url("http://[::1]:8080/v1/").unwrap();
        assert_eq!((v6.connect_host.as_str(), v6.host_header.as_str(), v6.port), ("::1", "[::1]:8080", 8080));
        assert_eq!(v6.path_prefix, "/v1");

        let v6_def = parse_http_url("http://[2001:db8::1]").unwrap();
        assert_eq!((v6_def.connect_host.as_str(), v6_def.port), ("2001:db8::1", 80));

        for bad in [
            "http://:8080",
            "http://[not-ipv6]:8080",
            "http://[::1]junk",
            "http://127.0.0.1:+8080",
            "http://127.0.0.1:0",
            "http://a:b:80",
            "http://host[1]:80",
            "http://127.0.0.1:8080/đường",
            "http://máy-chủ:8080",
            "http://127.0.0.1:8080\r\n",
        ] {
            assert!(parse_http_url(bad).is_none(), "expected rejection for {bad}");
        }
    }
}
