// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
use lodos_audio_relay::{parse_args, run};
use std::env;

fn main() {
    let args = match parse_args(env::args()) {
        Ok(a) => a,
        Err(e) => {
            eprintln!("{e}");
            std::process::exit(2);
        }
    };
    if let Err(e) = run(&args) {
        eprintln!("lodos-audio-relay: {e}");
        std::process::exit(1);
    }
}
