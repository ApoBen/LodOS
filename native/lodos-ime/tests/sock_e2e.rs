// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
//! End-to-end: run the built `lodos-ime --dry-run` against a fake app socket.
//! No Wayland compositor needed; runs in default and `--features wl` builds.

use lodos_ime::proto::{encode_app, AppMsg, KeyName};
use std::io::{BufRead, BufReader, Write};
use std::os::unix::net::UnixListener;
use std::path::PathBuf;
use std::process::{Command, Stdio};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

fn unique_dir() -> PathBuf {
    let nanos = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap()
        .as_nanos();
    let dir = std::env::temp_dir().join(format!("lodos-ime-e2e-{}-{nanos}", std::process::id()));
    std::fs::create_dir_all(&dir).unwrap();
    dir
}

#[test]
fn dry_run_prints_act_lines_in_order() {
    let dir = unique_dir();
    let sock = dir.join("ime.sock");
    let listener = UnixListener::bind(&sock).unwrap();

    let child = Command::new(env!("CARGO_BIN_EXE_lodos-ime"))
        .arg("--dry-run")
        .env("LODOS_IME_SOCK", &sock)
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .expect("spawn lodos-ime");

    let (mut conn, _) = listener.accept().unwrap();
    conn.set_read_timeout(Some(Duration::from_secs(10)))
        .unwrap();

    // The client opens with `hello 1`.
    let mut hello = String::new();
    {
        // Scoped so the dup'd fd is closed before we wait on the child (EOF).
        let mut reader = BufReader::new(conn.try_clone().unwrap());
        reader.read_line(&mut hello).unwrap();
    }
    assert_eq!(hello, "hello 1\n");

    let msgs = [
        AppMsg::Hello(1),
        AppMsg::Commit("ğşıİ Merhaba".to_owned()),
        AppMsg::Preedit("ğş".to_owned(), 1),
        AppMsg::Delete(1, 0),
        AppMsg::Key(KeyName::Enter),
    ];
    for m in &msgs {
        writeln!(conn, "{}", encode_app(m)).unwrap();
    }
    // Malformed line: client must report on stderr and keep going.
    writeln!(conn, "bogus payload").unwrap();
    // Valid line after the malformed one must still be delivered.
    writeln!(conn, "{}", encode_app(&AppMsg::Commit("ı".to_owned()))).unwrap();
    conn.flush().unwrap();
    drop(conn);

    let out = child.wait_with_output().expect("wait lodos-ime");
    let _ = std::fs::remove_dir_all(&dir);

    assert!(out.status.success(), "exit {:?}", out.status);
    let stdout = String::from_utf8(out.stdout).expect("stdout is UTF-8");
    let lines: Vec<&str> = stdout.lines().collect();
    assert_eq!(
        lines,
        [
            "ACT hello 1",
            "ACT commit ğşıİ Merhaba",
            "ACT preedit ğş 1",
            "ACT delete 1 0",
            "ACT key Enter",
            "ACT commit ı",
        ]
    );

    let stderr = String::from_utf8_lossy(&out.stderr);
    assert!(stderr.contains("ERR"), "stderr: {stderr}");
}
