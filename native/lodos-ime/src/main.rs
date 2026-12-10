// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
//! `lodos-ime`: connects the Android IME bridge socket to zwp_input_method_v2.
//!
//! `--dry-run` (any build): connect to the socket, print one `ACT ...` line
//! per decoded app message to stdout, exit 0 when the socket closes. No Wayland.

use std::io::Write;

const VERSION: &str = env!("CARGO_PKG_VERSION");

fn print_version_if_asked() {
    if std::env::args()
        .skip(1)
        .any(|a| a == "--version" || a == "-V")
    {
        println!("lodos-ime {VERSION}");
        std::process::exit(0);
    }
}

fn dry_run() -> i32 {
    use lodos_ime::client::{act_line, socket_path, Client};

    let path = socket_path();
    let (_client, rx) = match Client::connect(&path) {
        Ok(v) => v,
        Err(e) => {
            eprintln!("lodos-ime: connect {}: {e}", path.display());
            return 1;
        }
    };
    let stdout = std::io::stdout();
    for msg in rx {
        let mut out = stdout.lock();
        let _ = writeln!(out, "{}", act_line(&msg));
        let _ = out.flush();
    }
    0
}

#[cfg(feature = "wl")]
fn run_wl() {
    use lodos_ime::client::{socket_path, Client};

    let path = socket_path();
    let (client, rx) = match Client::connect(&path) {
        Ok(v) => v,
        Err(e) => {
            eprintln!("lodos-ime: connect {}: {e}", path.display());
            std::process::exit(1);
        }
    };
    if let Err(e) = lodos_ime::im::run(&client, rx) {
        eprintln!("lodos-ime: {e}");
        std::process::exit(1);
    }
}

#[cfg(not(feature = "wl"))]
fn run_wl() {
    eprintln!("lodos-ime: built without wl");
    std::process::exit(2);
}

fn main() {
    print_version_if_asked();
    if std::env::args().skip(1).any(|a| a == "--dry-run") {
        std::process::exit(dry_run());
    }
    run_wl();
}
