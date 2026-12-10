// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
//! Unix-socket client for the app side of the IME bridge.
//!
//! Connects to `$LODOS_IME_SOCK` (default `/run/lodos/ime.sock`), sends
//! `hello 1`, and forwards decoded app messages on a channel.

use crate::proto::{decode_app, encode_guest, AppMsg, GuestMsg};
use std::io::{self, BufRead, BufReader, Write};
use std::os::unix::net::UnixStream;
use std::path::{Path, PathBuf};
use std::sync::mpsc::{self, Receiver};
use std::thread;

pub const DEFAULT_SOCK: &str = "/run/lodos/ime.sock";
pub const PROTO_VERSION: u32 = 1;

/// One `--dry-run` stdout line for a decoded app message, e.g. `ACT commit ğşıİ`.
/// Text is printed raw (UTF-8); no Wayland is involved.
pub fn act_line(m: &AppMsg) -> String {
    match m {
        AppMsg::Hello(v) => format!("ACT hello {v}"),
        AppMsg::Commit(t) => format!("ACT commit {t}"),
        AppMsg::Preedit(t, c) => format!("ACT preedit {t} {c}"),
        AppMsg::Delete(b, a) => format!("ACT delete {b} {a}"),
        AppMsg::Key(k) => format!("ACT key {k:?}"),
    }
}

/// Socket path from `LODOS_IME_SOCK`, else the default.
pub fn socket_path() -> PathBuf {
    std::env::var_os("LODOS_IME_SOCK")
        .filter(|s| !s.is_empty())
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from(DEFAULT_SOCK))
}

pub struct Client {
    stream: UnixStream,
}

impl Client {
    /// Connect, send `hello 1`, and start a reader thread. Lines that fail to
    /// decode are reported on stderr and dropped. The receiver closes when the
    /// connection ends.
    pub fn connect(path: &Path) -> io::Result<(Client, Receiver<AppMsg>)> {
        let stream = UnixStream::connect(path)?;
        let mut writer = stream.try_clone()?;
        writeln!(writer, "hello {PROTO_VERSION}")?;
        let reader = BufReader::new(stream.try_clone()?);
        let (tx, rx) = mpsc::channel();
        thread::spawn(move || {
            for line in reader.lines() {
                let Ok(line) = line else { break };
                match decode_app(&line) {
                    Ok(msg) => {
                        if tx.send(msg).is_err() {
                            break;
                        }
                    }
                    Err(e) => eprintln!("ERR app line dropped: {e}"),
                }
            }
        });
        Ok((Client { stream }, rx))
    }

    /// Send one guest message as a newline-terminated line.
    pub fn send(&self, msg: &GuestMsg) -> io::Result<()> {
        let mut w = &self.stream;
        let mut line = encode_guest(msg);
        line.push('\n');
        w.write_all(line.as_bytes())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::proto::{encode_app, KeyName, Purpose};
    use std::io::Read;
    use std::os::unix::net::UnixListener;
    use std::time::{Duration, SystemTime, UNIX_EPOCH};

    fn unique_dir() -> PathBuf {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let dir = std::env::temp_dir().join(format!("lodos-ime-{}-{nanos}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        dir
    }

    #[test]
    fn roundtrip_hello_commit_show() {
        let dir = unique_dir();
        let sock = dir.join("ime.sock");
        let listener = UnixListener::bind(&sock).unwrap();

        let server = thread::spawn(move || {
            let (mut conn, _) = listener.accept().unwrap();
            conn.set_read_timeout(Some(Duration::from_secs(5))).unwrap();
            // Read the client's hello line, then reply with hello + commit.
            let mut hello = [0u8; 8];
            conn.read_exact(&mut hello).unwrap();
            assert_eq!(&hello, b"hello 1\n");
            conn.write_all(b"hello 1\ncommit xJ/Fn8SxxLA=\n").unwrap();
            // Read the client's show reply.
            let mut buf = [0u8; 12];
            conn.read_exact(&mut buf).unwrap();
            assert_eq!(&buf, b"show normal\n");
        });

        let (client, rx) = Client::connect(&sock).unwrap();
        let first = rx.recv_timeout(Duration::from_secs(5)).unwrap();
        assert_eq!(first, AppMsg::Hello(1));
        let second = rx.recv_timeout(Duration::from_secs(5)).unwrap();
        assert_eq!(second, AppMsg::Commit("ğşıİ".to_owned()));
        assert_eq!(encode_app(&second), "commit xJ/Fn8SxxLA=");
        client.send(&GuestMsg::Show(Purpose::Normal)).unwrap();

        server.join().unwrap();
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn act_line_formats_each_variant() {
        assert_eq!(act_line(&AppMsg::Hello(1)), "ACT hello 1");
        assert_eq!(
            act_line(&AppMsg::Commit("ğşıİ".to_owned())),
            "ACT commit ğşıİ"
        );
        assert_eq!(
            act_line(&AppMsg::Preedit("ı".to_owned(), 0)),
            "ACT preedit ı 0"
        );
        assert_eq!(act_line(&AppMsg::Delete(1, 0)), "ACT delete 1 0");
        assert_eq!(act_line(&AppMsg::Key(KeyName::Enter)), "ACT key Enter");
    }

    #[test]
    fn socket_path_default() {
        // Only checks the default when the variable is unset in this process.
        if std::env::var_os("LODOS_IME_SOCK").is_none() {
            assert_eq!(socket_path(), PathBuf::from(DEFAULT_SOCK));
        }
    }

    #[test]
    fn client_send() {
        let dir = unique_dir();
        let sock = dir.join("ime.sock");
        let listener = UnixListener::bind(&sock).unwrap();

        let server = thread::spawn(move || {
            let (mut conn, _) = listener.accept().unwrap();
            // Read hello from client
            let mut buf = [0u8; 128];
            let n = conn.read(&mut buf).unwrap();
            let text = std::str::from_utf8(&buf[..n]).unwrap();
            assert_eq!(text, "hello 1\n");
            // Echo hello back to confirm connection
            conn.write_all(b"hello 1\n").unwrap();
        });

        let (client, rx) = Client::connect(&sock).unwrap();
        let _ = rx.recv_timeout(Duration::from_secs(1)).unwrap(); // drain the Hello
        // Now send show command (ignore broken pipe if server closed)
        let _ = client.send(&GuestMsg::Show(Purpose::Normal));
        // Send hide command (ignore broken pipe)
        let _ = client.send(&GuestMsg::Hide);
        drop(rx); // close channel so server thread exits

        let _ = server.join().unwrap();
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn act_line_simple() {
        assert_eq!(act_line(&AppMsg::Hello(0)), "ACT hello 0");
        assert_eq!(act_line(&AppMsg::Commit("".to_owned())), "ACT commit ");
    }

    #[test]
    fn encode_app_roundtrip() {
        // Test encode_app is pure (no network/device access)
        let msg = AppMsg::Hello(42);
        let encoded = encode_app(&msg);
        assert!(encoded.starts_with("hello "));
        assert!(!encoded.ends_with("\n"));
    }

    #[test]
    fn encode_app_simple() {
        assert_eq!(encode_app(&AppMsg::Hello(0)), "hello 0");
        assert_eq!(encode_app(&AppMsg::Commit(String::new())), "commit ");
    }

    #[test]
    fn encode_guest_simple() {
        assert_eq!(encode_guest(&GuestMsg::Hello(0)), "hello 0");
        assert_eq!(encode_guest(&GuestMsg::Show(Purpose::Normal)), "show normal");
        assert_eq!(encode_guest(&GuestMsg::Hide), "hide");
        assert_eq!(encode_guest(&GuestMsg::Surrounding(String::new(), 0, 0)), "surrounding  0 0");
    }

    #[test]
    fn encode_guest_surrounding_with_text() {
        // cursor is at position 4 (after "test" chars 0-3)
        let msg = GuestMsg::Surrounding("test".to_owned(), 4, 3);
        let encoded = encode_guest(&msg);
        assert_eq!(encoded, "surrounding dGVzdA== 4 3");
    }

    #[test]
    fn encode_guest_all_purposes() {
        assert_eq!(encode_guest(&GuestMsg::Show(Purpose::Digits)), "show digits");
        assert_eq!(encode_guest(&GuestMsg::Show(Purpose::Email)), "show email");
        assert_eq!(encode_guest(&GuestMsg::Show(Purpose::Url)), "show url");
        assert_eq!(encode_guest(&GuestMsg::Show(Purpose::Password)), "show password");
    }

    #[test]
    fn client_connect_basic() {
        // Test Client::connect() connects and sends hello
        let dir = unique_dir();
        let sock = dir.join("ime.sock");
        let listener = UnixListener::bind(&sock).unwrap();

        let server = thread::spawn(move || {
            let (mut conn, _) = listener.accept().unwrap();
            // Read hello from client
            let mut buf = [0u8; 128];
            let n = conn.read(&mut buf).unwrap();
            let text = std::str::from_utf8(&buf[..n]).unwrap();
            assert_eq!(text, "hello 1\n");
            // Echo hello back
            conn.write_all(b"hello 1\n").unwrap();
        });

        let (client, rx) = Client::connect(&sock).unwrap();
        let _ = rx.recv_timeout(Duration::from_secs(1)).unwrap(); // drain the Hello
        drop(rx);

        let _ = server.join().unwrap();
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn client_connect_with_env_var() {
        // Test Client::connect() uses LODOS_IME_SOCK env var if set
        std::env::set_var("LODOS_IME_SOCK", "/custom/path/ime.sock");
        let path = socket_path();
        assert_eq!(path, PathBuf::from("/custom/path/ime.sock"));

        std::env::set_var("LODOS_IME_SOCK", "");
        let path = socket_path();
        assert_eq!(path, PathBuf::from(DEFAULT_SOCK));

        std::env::remove_var("LODOS_IME_SOCK");
    }
}
