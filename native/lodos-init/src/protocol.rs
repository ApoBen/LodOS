// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
use std::io::{self, BufRead, BufReader, Read, Write};
use std::os::unix::net::UnixStream;
use std::path::Path;
use std::time::Duration;

pub const DEFAULT_SOCKET_PATH: &str = "/run/lodos-init.sock";

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Request {
    Start(Vec<String>),
    Stop(Vec<String>),
    Restart(Vec<String>),
    Status(String),
    IsActive(String),
    Enable { units: Vec<String>, now: bool },
    Disable { units: Vec<String>, now: bool },
    ListUnits { all: bool },
    DaemonReload,
    Ping,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Response {
    pub exit_code: i32,
    pub stdout: String,
    pub stderr: String,
}

impl Response {
    pub fn ok(stdout: impl Into<String>) -> Self {
        Self {
            exit_code: 0,
            stdout: stdout.into(),
            stderr: String::new(),
        }
    }

    pub fn err(exit_code: i32, stderr: impl Into<String>) -> Self {
        Self {
            exit_code,
            stdout: String::new(),
            stderr: stderr.into(),
        }
    }

    pub fn with_code(exit_code: i32, stdout: impl Into<String>, stderr: impl Into<String>) -> Self {
        Self {
            exit_code,
            stdout: stdout.into(),
            stderr: stderr.into(),
        }
    }
}

fn sanitize_token(s: &str) -> String {
    s.chars()
        .filter(|c| *c != '\n' && *c != '\r' && *c != '\t')
        .collect()
}

pub fn encode_request(req: &Request) -> String {
    let mut parts: Vec<String> = Vec::new();
    match req {
        Request::Start(units) => {
            parts.push("start".to_string());
            parts.extend(units.iter().map(|u| sanitize_token(u)));
        }
        Request::Stop(units) => {
            parts.push("stop".to_string());
            parts.extend(units.iter().map(|u| sanitize_token(u)));
        }
        Request::Restart(units) => {
            parts.push("restart".to_string());
            parts.extend(units.iter().map(|u| sanitize_token(u)));
        }
        Request::Status(unit) => {
            parts.push("status".to_string());
            parts.push(sanitize_token(unit));
        }
        Request::IsActive(unit) => {
            parts.push("is-active".to_string());
            parts.push(sanitize_token(unit));
        }
        Request::Enable { units, now } => {
            parts.push(if *now { "enable-now" } else { "enable" }.to_string());
            parts.extend(units.iter().map(|u| sanitize_token(u)));
        }
        Request::Disable { units, now } => {
            parts.push(if *now { "disable-now" } else { "disable" }.to_string());
            parts.extend(units.iter().map(|u| sanitize_token(u)));
        }
        Request::ListUnits { all } => {
            parts.push(if *all { "list-units-all" } else { "list-units" }.to_string());
        }
        Request::DaemonReload => {
            parts.push("daemon-reload".to_string());
        }
        Request::Ping => {
            parts.push("ping".to_string());
        }
    }
    let mut line = parts.join("\t");
    line.push('\n');
    line
}

pub fn decode_request(line: &str) -> Result<Request, String> {
    let trimmed = line.trim_end_matches(['\n', '\r']);
    if trimmed.is_empty() {
        return Err("empty request".to_string());
    }
    let mut parts = trimmed.split('\t');
    let cmd = parts.next().unwrap_or("");
    let args: Vec<String> = parts
        .filter(|s| !s.is_empty())
        .map(|s| s.to_string())
        .collect();
    match cmd {
        "start" => {
            if args.is_empty() {
                Err("start requires at least one unit".to_string())
            } else {
                Ok(Request::Start(args))
            }
        }
        "stop" => {
            if args.is_empty() {
                Err("stop requires at least one unit".to_string())
            } else {
                Ok(Request::Stop(args))
            }
        }
        "restart" => {
            if args.is_empty() {
                Err("restart requires at least one unit".to_string())
            } else {
                Ok(Request::Restart(args))
            }
        }
        "status" => {
            if args.len() != 1 {
                Err("status requires a unit name".to_string())
            } else {
                Ok(Request::Status(args[0].clone()))
            }
        }
        "is-active" => {
            if args.len() != 1 {
                Err("is-active requires a unit name".to_string())
            } else {
                Ok(Request::IsActive(args[0].clone()))
            }
        }
        "enable" => {
            if args.is_empty() {
                Err("enable requires at least one unit".to_string())
            } else {
                Ok(Request::Enable {
                    units: args,
                    now: false,
                })
            }
        }
        "enable-now" => {
            if args.is_empty() {
                Err("enable requires at least one unit".to_string())
            } else {
                Ok(Request::Enable {
                    units: args,
                    now: true,
                })
            }
        }
        "disable" => {
            if args.is_empty() {
                Err("disable requires at least one unit".to_string())
            } else {
                Ok(Request::Disable {
                    units: args,
                    now: false,
                })
            }
        }
        "disable-now" => {
            if args.is_empty() {
                Err("disable requires at least one unit".to_string())
            } else {
                Ok(Request::Disable {
                    units: args,
                    now: true,
                })
            }
        }
        "list-units" => Ok(Request::ListUnits { all: false }),
        "list-units-all" => Ok(Request::ListUnits { all: true }),
        "daemon-reload" => Ok(Request::DaemonReload),
        "ping" => Ok(Request::Ping),
        other => Err(format!("unknown command: {}", other)),
    }
}

pub fn write_response<W: Write>(mut w: W, resp: &Response) -> io::Result<()> {
    let header = format!(
        "EXIT {}\nOUT {}\nERR {}\n",
        resp.exit_code,
        resp.stdout.len(),
        resp.stderr.len()
    );
    w.write_all(header.as_bytes())?;
    w.write_all(resp.stdout.as_bytes())?;
    w.write_all(resp.stderr.as_bytes())?;
    w.flush()
}

pub fn read_response<R: Read>(r: R) -> io::Result<Response> {
    let mut br = BufReader::new(r);
    let mut exit_line = String::new();
    let mut out_line = String::new();
    let mut err_line = String::new();
    br.read_line(&mut exit_line)?;
    br.read_line(&mut out_line)?;
    br.read_line(&mut err_line)?;

    let exit_code: i32 = exit_line
        .trim()
        .strip_prefix("EXIT ")
        .and_then(|s| s.parse().ok())
        .ok_or_else(|| io::Error::new(io::ErrorKind::InvalidData, "malformed EXIT header"))?;
    let out_len: usize = out_line
        .trim()
        .strip_prefix("OUT ")
        .and_then(|s| s.parse().ok())
        .ok_or_else(|| io::Error::new(io::ErrorKind::InvalidData, "malformed OUT header"))?;
    let err_len: usize = err_line
        .trim()
        .strip_prefix("ERR ")
        .and_then(|s| s.parse().ok())
        .ok_or_else(|| io::Error::new(io::ErrorKind::InvalidData, "malformed ERR header"))?;

    let mut out_buf = vec![0u8; out_len];
    br.read_exact(&mut out_buf)?;
    let mut err_buf = vec![0u8; err_len];
    br.read_exact(&mut err_buf)?;

    Ok(Response {
        exit_code,
        stdout: String::from_utf8_lossy(&out_buf).into_owned(),
        stderr: String::from_utf8_lossy(&err_buf).into_owned(),
    })
}

pub fn read_request<R: Read>(r: R) -> io::Result<Result<Request, String>> {
    let mut br = BufReader::new(r);
    let mut line = String::new();
    br.read_line(&mut line)?;
    Ok(decode_request(&line))
}

pub fn send_request(socket_path: &Path, req: &Request) -> io::Result<Response> {
    let mut stream = UnixStream::connect(socket_path)?;
    let _ = stream.set_read_timeout(Some(Duration::from_secs(30)));
    let _ = stream.set_write_timeout(Some(Duration::from_secs(10)));
    let encoded = encode_request(req);
    stream.write_all(encoded.as_bytes())?;
    stream.flush()?;
    read_response(stream)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::os::unix::net::UnixListener;
    use std::thread;
    use tempfile::TempDir;

    #[test]
    fn encode_decode_roundtrip_all_commands() {
        let reqs = vec![
            Request::Start(vec!["a.service".into(), "b.service".into()]),
            Request::Stop(vec!["a.service".into()]),
            Request::Restart(vec!["x.service".into()]),
            Request::Status("y.service".into()),
            Request::IsActive("z.service".into()),
            Request::Enable {
                units: vec!["e.service".into()],
                now: false,
            },
            Request::Enable {
                units: vec!["e2.service".into()],
                now: true,
            },
            Request::Disable {
                units: vec!["d.service".into()],
                now: false,
            },
            Request::Disable {
                units: vec!["d2.service".into()],
                now: true,
            },
            Request::ListUnits { all: false },
            Request::ListUnits { all: true },
            Request::DaemonReload,
            Request::Ping,
        ];
        for req in &reqs {
            let line = encode_request(req);
            assert!(line.ends_with('\n'), "encoded line must end with newline");
            assert_eq!(
                &decode_request(&line).unwrap(),
                req,
                "roundtrip failed for {:?}",
                req
            );
        }
    }

    #[test]
    fn decode_errors_on_empty_unknown_and_arity() {
        assert_eq!(decode_request(""), Err("empty request".to_string()));
        assert_eq!(decode_request("\n"), Err("empty request".to_string()));
        assert_eq!(
            decode_request("bogus\n"),
            Err("unknown command: bogus".to_string())
        );
        assert_eq!(
            decode_request("start\n"),
            Err("start requires at least one unit".to_string())
        );
        assert_eq!(
            decode_request("stop\n"),
            Err("stop requires at least one unit".to_string())
        );
        assert_eq!(
            decode_request("status\n"),
            Err("status requires a unit name".to_string())
        );
        assert_eq!(
            decode_request("status\ta.service\tb.service\n"),
            Err("status requires a unit name".to_string())
        );
        assert_eq!(
            decode_request("is-active\n"),
            Err("is-active requires a unit name".to_string())
        );
        assert_eq!(
            decode_request("enable-now\n"),
            Err("enable requires at least one unit".to_string())
        );
        assert_eq!(
            decode_request("disable\n"),
            Err("disable requires at least one unit".to_string())
        );
    }

    #[test]
    fn encode_sanitizes_and_decode_ignores_empty_fields() {
        // Unit names with newline/tab/CR must not be able to inject protocol lines.
        let req = Request::Start(vec!["a.service\nstop\r\nb\tc".into()]);
        let line = encode_request(&req);
        assert_eq!(line.matches('\n').count(), 1, "must be exactly one line");
        assert_eq!(
            decode_request(&line).unwrap(),
            Request::Start(vec!["a.servicestopbc".into()])
        );
        // Empty fields are dropped by decode.
        assert_eq!(
            decode_request("start\ta.service\t\tb.service\n").unwrap(),
            Request::Start(vec!["a.service".into(), "b.service".into()])
        );
    }

    #[test]
    fn response_roundtrip_via_vec() {
        let resp = Response::with_code(3, "out-data", "err-data");
        let mut buf: Vec<u8> = Vec::new();
        write_response(&mut buf, &resp).unwrap();
        let got = read_response(buf.as_slice()).unwrap();
        assert_eq!(got, resp);
        // Empty streams still roundtrip.
        let mut buf: Vec<u8> = Vec::new();
        write_response(&mut buf, &Response::ok("")).unwrap();
        let got = read_response(buf.as_slice()).unwrap();
        assert_eq!(got.exit_code, 0);
        assert_eq!(got.stdout, "");
        assert_eq!(got.stderr, "");
    }

    #[test]
    fn read_response_rejects_malformed_headers() {
        // Missing/garbled EXIT header.
        let err = read_response(&b"OUT 0\nERR 0\n"[..]).unwrap_err();
        assert_eq!(err.kind(), io::ErrorKind::InvalidData);
        // Garbled OUT length.
        assert_eq!(
            read_response(&b"EXIT 0\nOUT x\nERR 0\n"[..])
                .unwrap_err()
                .kind(),
            io::ErrorKind::InvalidData
        );
        // Truncated body: header promises 5 bytes, stream ends early.
        assert!(read_response(&b"EXIT 1\nOUT 5\nERR 0\nab"[..]).is_err());
    }

    #[test]
    fn send_request_over_unix_socket() {
        let dir = TempDir::new().unwrap();
        let path = dir.path().join("s.sock");
        let listener = UnixListener::bind(&path).unwrap();
        let server = thread::spawn(move || {
            let (stream, _) = listener.accept().unwrap();
            let req = read_request(stream.try_clone().unwrap()).unwrap().unwrap();
            assert_eq!(req, Request::Status("a.service".into()));
            write_response(stream, &Response::ok("active")).unwrap();
        });
        let resp = send_request(&path, &Request::Status("a.service".into())).unwrap();
        server.join().unwrap();
        assert_eq!(resp.exit_code, 0);
        assert_eq!(resp.stdout, "active");
    }

    #[test]
    fn protocol_decode_status_and_isactive() {
        assert_eq!(
            decode_request("status\tfoo.service\n").unwrap(),
            Request::Status("foo.service".into())
        );
        assert_eq!(
            decode_request("is-active\tbar.service").unwrap(),
            Request::IsActive("bar.service".into())
        );
        // CRLF and missing-newline variants decode the same.
        assert_eq!(
            decode_request("status\tfoo.service\r\n").unwrap(),
            Request::Status("foo.service".into())
        );
        assert_eq!(
            decode_request("is-active\tbar.service\r\n").unwrap(),
            Request::IsActive("bar.service".into())
        );
    }

    #[test]
    fn protocol_response_constructors() {
        let ok = Response::ok("hi");
        assert_eq!(ok.exit_code, 0);
        assert_eq!(ok.stdout, "hi");
        assert_eq!(ok.stderr, "");

        let err = Response::err(3, "bad");
        assert_eq!(err.exit_code, 3);
        assert_eq!(err.stdout, "");
        assert_eq!(err.stderr, "bad");

        let wc = Response::with_code(7, "o", "e");
        assert_eq!(wc.exit_code, 7);
        assert_eq!(wc.stdout, "o");
        assert_eq!(wc.stderr, "e");

        assert_eq!(DEFAULT_SOCKET_PATH, "/run/lodos-init.sock");
    }

    #[test]
    fn protocol_enable_disable_flags() {
        // `now` is encoded as the enable-now / disable-now command, not a flag argument.
        assert_eq!(
            decode_request("enable-now\tbaz.service").unwrap(),
            Request::Enable {
                units: vec!["baz.service".into()],
                now: true,
            }
        );
        assert_eq!(
            decode_request("disable\tqux.service").unwrap(),
            Request::Disable {
                units: vec!["qux.service".into()],
                now: false,
            }
        );
        // Round-trip through the encoder.
        let req = Request::Enable {
            units: vec!["baz.service".into()],
            now: true,
        };
        assert_eq!(encode_request(&req), "enable-now\tbaz.service\n");
        assert_eq!(decode_request(&encode_request(&req)).unwrap(), req);
    }
}
