// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
use lodos_audio::{Backend, Server, WavBackend};
use std::path::PathBuf;

fn env_or<T: std::str::FromStr>(k: &str, d: T) -> T {
    std::env::var(k).ok().and_then(|v| v.parse().ok()).unwrap_or(d)
}

fn main() {
    if std::env::var("LODOS_AUDIO_MODE").as_deref() == Ok("mic") {
        return run_mic();
    }
    // env: LODOS_AUDIO_SOCK (required), LODOS_AUDIO_RATE=48000, LODOS_AUDIO_CH=2,
    //      LODOS_AUDIO_BACKEND=wav|aaudio, LODOS_AUDIO_WAV=out.wav, LODOS_AUDIO_WAV_TRIM=1,
    //      LODOS_AUDIO_MAX_CLIENTS (default: unlimited)
    let sock = match std::env::var_os("LODOS_AUDIO_SOCK") {
        Some(s) => PathBuf::from(s),
        None => {
            eprintln!("lodos-audio: LODOS_AUDIO_SOCK not set");
            std::process::exit(2);
        }
    };
    let rate = env_or("LODOS_AUDIO_RATE", 48000u32);
    let ch = env_or("LODOS_AUDIO_CH", 2u16);
    let max = std::env::var("LODOS_AUDIO_MAX_CLIENTS").ok().and_then(|v| v.parse().ok());
    let kind = std::env::var("LODOS_AUDIO_BACKEND").unwrap_or_else(|_| default_backend().into());
    let mut be: Box<dyn Backend> = match kind.as_str() {
        "wav" => Box::new(
            WavBackend::new(std::env::var("LODOS_AUDIO_WAV").unwrap_or_else(|_| "lodos-audio.wav".into()))
                .trim_leading_silence(env_or("LODOS_AUDIO_WAV_TRIM", 0u8) == 1),
        ),
        #[cfg(feature = "android")]
        "aaudio" => Box::new(lodos_audio::aaudio::AAudioBackend::default()),
        k => {
            eprintln!("lodos-audio: unknown backend {k}");
            std::process::exit(2);
        }
    };
    let srv = Server::bind(&sock, rate, ch).unwrap_or_else(|e| {
        eprintln!("lodos-audio: bind {}: {e}", sock.display());
        std::process::exit(1);
    });
    eprintln!("[lodos-audio] listening {} rate={rate} ch={ch} backend={kind}", sock.display());
    if let Err(e) = srv.run(be.as_mut(), max) {
        eprintln!("lodos-audio: {e}");
        std::process::exit(1);
    }
}

/// Test mode (LODOS_AUDIO_MODE=mic): a tone as microphone for LODOS_AUDIO_FIFO; LODOS_AUDIO_ALLOW=1 = permission given.
fn run_mic() {
    struct Tone(u32);
    impl lodos_audio::capture::Source for Tone {
        fn open(&mut self, _: u32, _: u16) -> std::io::Result<()> { eprintln!("[mic] open"); Ok(()) }
        fn read(&mut self, out: &mut [i16]) -> std::io::Result<usize> {
            std::thread::sleep(std::time::Duration::from_millis(10));
            for s in out.iter_mut() { *s = (8000.0 * (self.0 as f32 * 0.0576).sin()) as i16; self.0 += 1; }
            Ok(out.len())
        }
        fn close(&mut self) -> std::io::Result<()> { eprintln!("[mic] close"); Ok(()) }
    }
    let fifo = std::env::var("LODOS_AUDIO_FIFO").unwrap_or_default();
    let allowed = std::sync::atomic::AtomicBool::new(env_or("LODOS_AUDIO_ALLOW", 0u8) == 1);
    loop {
        let _ = lodos_audio::capture::serve(&fifo, &mut Tone(0), &allowed, &|on| eprintln!("[mic] recording={on}"));
        std::thread::sleep(std::time::Duration::from_millis(200));
    }
}

fn default_backend() -> &'static str {
    if cfg!(feature = "android") { "aaudio" } else { "wav" }
}
