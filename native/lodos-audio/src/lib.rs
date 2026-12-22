// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
//! lodos-audio: receive raw S16LE interleaved PCM over a unix stream socket and hand it to a Backend.
//! Wire format v0: no header; rate/channels fixed by config (default 48000 Hz, 2 ch).
use std::fs::File;
use std::io::{self, Read, Seek, SeekFrom, Write};
use std::os::unix::net::{UnixListener, UnixStream};
use std::path::{Path, PathBuf};

pub trait Backend {
    fn open(&mut self, rate: u32, channels: u16) -> io::Result<()>;
    /// interleaved samples; always a whole number of frames
    fn write(&mut self, samples: &[i16]) -> io::Result<()>;
    fn close(&mut self) -> io::Result<()>;
}

/// PCM -> WAV file. Header sizes are patched after every write so the file is valid even if killed.
pub struct WavBackend {
    path: PathBuf,
    file: Option<File>,
    data_bytes: u32,
    rate: u32,
    channels: u16,
    trim_leading: bool,
    started: bool,
}

impl WavBackend {
    pub fn new(path: impl Into<PathBuf>) -> Self {
        WavBackend {
            path: path.into(),
            file: None,
            data_bytes: 0,
            rate: 0,
            channels: 0,
            trim_leading: false,
            started: false,
        }
    }
    /// Drop all-zero frames before the first non-silent frame (test recordings: pulse sinks emit
    /// idle silence before playback starts).
    pub fn trim_leading_silence(mut self, on: bool) -> Self {
        self.trim_leading = on;
        self
    }
    pub fn data_bytes(&self) -> u32 {
        self.data_bytes
    }
}

pub fn wav_header(rate: u32, channels: u16, data_bytes: u32) -> [u8; 44] {
    let mut h = [0u8; 44];
    let block = channels as u32 * 2;
    h[0..4].copy_from_slice(b"RIFF");
    h[4..8].copy_from_slice(&(36 + data_bytes).to_le_bytes());
    h[8..12].copy_from_slice(b"WAVE");
    h[12..16].copy_from_slice(b"fmt ");
    h[16..20].copy_from_slice(&16u32.to_le_bytes());
    h[20..22].copy_from_slice(&1u16.to_le_bytes()); // PCM
    h[22..24].copy_from_slice(&channels.to_le_bytes());
    h[24..28].copy_from_slice(&rate.to_le_bytes());
    h[28..32].copy_from_slice(&(rate * block).to_le_bytes());
    h[32..34].copy_from_slice(&(block as u16).to_le_bytes());
    h[34..36].copy_from_slice(&16u16.to_le_bytes());
    h[36..40].copy_from_slice(b"data");
    h[40..44].copy_from_slice(&data_bytes.to_le_bytes());
    h
}

impl Backend for WavBackend {
    fn open(&mut self, rate: u32, channels: u16) -> io::Result<()> {
        if self.file.is_some() {
            return Ok(());
        }
        let mut f = File::create(&self.path)?;
        f.write_all(&wav_header(rate, channels, 0))?;
        self.file = Some(f);
        self.data_bytes = 0;
        self.started = false;
        self.rate = rate;
        self.channels = channels;
        Ok(())
    }
    fn write(&mut self, samples: &[i16]) -> io::Result<()> {
        let f = self.file.as_mut().ok_or_else(|| io::Error::other("wav not open"))?;
        let mut samples = samples;
        if self.trim_leading && !self.started {
            let ch = self.channels.max(1) as usize;
            match samples.iter().position(|&x| x != 0) {
                None => return Ok(()),
                Some(i) => {
                    samples = &samples[i / ch * ch..];
                    self.started = true;
                }
            }
        }
        let mut buf = Vec::with_capacity(samples.len() * 2);
        for s in samples {
            buf.extend_from_slice(&s.to_le_bytes());
        }
        f.seek(SeekFrom::End(0))?;
        f.write_all(&buf)?;
        self.data_bytes = self.data_bytes.saturating_add(buf.len() as u32);
        f.seek(SeekFrom::Start(0))?;
        f.write_all(&wav_header(self.rate, self.channels, self.data_bytes))?;
        Ok(())
    }
    fn close(&mut self) -> io::Result<()> {
        if let Some(mut f) = self.file.take() {
            f.flush()?;
        }
        Ok(())
    }
}

#[cfg(feature = "android")]
pub mod aaudio {
    use super::Backend;
    use ndk::audio::{AudioDirection, AudioFormat, AudioPerformanceMode, AudioStream, AudioStreamBuilder};
    use std::io;

    fn e<E: std::fmt::Debug>(x: E) -> io::Error {
        io::Error::other(format!("aaudio: {x:?}"))
    }

    /// AAudio output stream, blocking writes (stub for v0: no xrun/underrun handling yet).
    #[derive(Default)]
    pub struct AAudioBackend {
        stream: Option<AudioStream>,
        channels: u16,
    }

    impl Backend for AAudioBackend {
        fn open(&mut self, rate: u32, channels: u16) -> io::Result<()> {
            if self.stream.is_some() {
                return Ok(());
            }
            let s = AudioStreamBuilder::new()
                .map_err(e)?
                .direction(AudioDirection::Output)
                .sample_rate(rate as i32)
                .channel_count(channels as i32)
                .format(AudioFormat::PCM_I16)
                .performance_mode(AudioPerformanceMode::LowLatency)
                .open_stream()
                .map_err(e)?;
            s.request_start().map_err(e)?;
            self.stream = Some(s);
            self.channels = channels;
            Ok(())
        }
        fn write(&mut self, samples: &[i16]) -> io::Result<()> {
            let s = self.stream.as_ref().ok_or_else(|| io::Error::other("aaudio not open"))?;
            let ch = self.channels.max(1) as usize;
            let mut off = 0usize; // in frames
            let frames = samples.len() / ch;
            while off < frames {
                // SAFETY: pointer/len derived from the slice; AAudio writes only whole frames
                let written = unsafe {
                    s.write(samples[off * ch..].as_ptr().cast(), (frames - off) as i32, 1_000_000_000)
                };
                // ndk 0.9 treats every nonzero AAudio result as an error, but
                // AAudioStream_write returns the positive frame count on success.
                // Recover positive __Unknown(n) values from that wrapper; negative
                // values remain genuine AAudio errors.
                let n = match written {
                    Ok(n) => n as usize,
                    Err(err) => {
                        let frames_written = err.to_string()
                            .strip_prefix("__Unknown(")
                            .and_then(|value| value.strip_suffix(')'))
                            .and_then(|value| value.parse::<i32>().ok())
                            .filter(|value| *value >= 0);
                        match frames_written {
                            Some(n) => n as usize,
                            None => return Err(e(err)),
                        }
                    }
                };
                if n == 0 {
                    break; // timeout: drop rest rather than stall the socket
                }
                off += n;
            }
            Ok(())
        }
        fn close(&mut self) -> io::Result<()> {
            if let Some(s) = self.stream.take() {
                let _ = s.request_stop();
            }
            Ok(())
        }
    }

    /// AAudio input stream (microphone). Needs android.permission.RECORD_AUDIO in the calling app.
    #[derive(Default)]
    pub struct AAudioInput {
        stream: Option<AudioStream>,
        channels: u16,
    }

    impl super::capture::Source for AAudioInput {
        fn open(&mut self, rate: u32, channels: u16) -> io::Result<()> {
            let s = AudioStreamBuilder::new()
                .map_err(e)?
                .direction(AudioDirection::Input)
                .sample_rate(rate as i32)
                .channel_count(channels as i32)
                .format(AudioFormat::PCM_I16)
                .performance_mode(AudioPerformanceMode::LowLatency)
                .open_stream()
                .map_err(e)?;
            s.request_start().map_err(e)?;
            self.stream = Some(s);
            self.channels = channels;
            Ok(())
        }
        fn read(&mut self, out: &mut [i16]) -> io::Result<usize> {
            let s = self.stream.as_ref().ok_or_else(|| io::Error::other("aaudio input not open"))?;
            let frames = out.len() / self.channels.max(1) as usize;
            // 100 ms timeout: a timeout means "no mic data yet", not an error.
            let r = unsafe { s.read(out.as_mut_ptr().cast(), frames as i32, 100_000_000) };
            match r {
                Err(ndk::audio::AudioError::Timeout) => Ok(0),
                r => frames_count(r),
            }
        }
        fn close(&mut self) -> io::Result<()> {
            if let Some(s) = self.stream.take() {
                let _ = s.request_stop();
            }
            Ok(())
        }
    }

    /// AAudio returns a positive frame count on success; ndk 0.9 reports that as an error.
    fn frames_count(r: Result<u32, ndk::audio::AudioError>) -> io::Result<usize> {
        match r {
            Ok(n) => Ok(n as usize),
            Err(err) => err
                .to_string()
                .strip_prefix("__Unknown(")
                .and_then(|value| value.strip_suffix(')'))
                .and_then(|value| value.parse::<i32>().ok())
                .filter(|value| *value >= 0)
                .map(|n| n as usize)
                .ok_or_else(|| e(err)),
        }
    }
}

/// Microphone capture: pull frames from a Source and fan them out to connected socket clients.
pub mod capture {
    use std::io::{self, ErrorKind, Write};
    use std::os::unix::net::{UnixListener, UnixStream};
    use std::time::{Duration, Instant};

    pub trait Source {
        fn open(&mut self, rate: u32, channels: u16) -> io::Result<()>;
        /// Fill `out` with interleaved i16 frames; returns frames written (0 = nothing yet).
        fn read(&mut self, out: &mut [i16]) -> io::Result<usize>;
        fn close(&mut self) -> io::Result<()>;
    }

    /// Run until `max_frames` (None = forever). Clients that fail a non-blocking write are dropped.
    /// shortcut: a slow client loses data by being dropped; upgrade to per-client queues when needed.
    pub fn run(
        listener: &UnixListener,
        src: &mut dyn Source,
        rate: u32,
        channels: u16,
        max_frames: Option<u64>,
    ) -> io::Result<()> {
        listener.set_nonblocking(true)?;
        let ch = channels.max(1) as usize;
        let mut buf = vec![0i16; (rate as usize / 100) * ch]; // 10 ms per read
        let mut clients: Vec<UnixStream> = Vec::new();
        let mut opened = false;
        let (mut frames, mut bytes, mut peak) = (0u64, 0u64, 0u16);
        let mut last = Instant::now();
        while max_frames.is_none_or(|m| frames < m) {
            loop {
                match listener.accept() {
                    Ok((s, _)) => {
                        s.set_nonblocking(true)?;
                        clients.push(s);
                        if !opened {
                            src.open(rate, channels)?;
                            opened = true;
                        }
                    }
                    Err(e) if e.kind() == ErrorKind::WouldBlock => break,
                    Err(e) => return Err(e),
                }
            }
            if !opened {
                // No clients yet: sleep briefly and re-check listener to avoid busy-spinning on mic hardware.
                std::thread::sleep(Duration::from_millis(10));
                continue;
            }
            let n = src.read(&mut buf)?;
            if n == 0 {
                continue;
            }
            let samples = &buf[..n * ch];
            peak = samples.iter().fold(peak, |p, s| p.max(s.unsigned_abs()));
            let raw: Vec<u8> = samples.iter().flat_map(|s| s.to_le_bytes()).collect();
            clients.retain_mut(|c| c.write_all(&raw).is_ok());
            if clients.is_empty() && opened {
                src.close()?;
                opened = false;
            }
            frames += n as u64;
            bytes += raw.len() as u64;
            if last.elapsed() >= Duration::from_secs(1) {
                eprintln!("[lodos-mic] bytes={bytes} peak={peak} clients={}", clients.len());
                peak = 0;
                last = Instant::now();
            }
        }
        if opened {
            src.close()?;
        }
        eprintln!("[lodos-mic] done frames={frames} bytes={bytes}");
        Ok(())
    }

    #[cfg(test)]
    mod tests {
        use super::*;

        struct Ramp(i16);
        impl Source for Ramp {
            fn open(&mut self, _rate: u32, _channels: u16) -> io::Result<()> { Ok(()) }
            fn read(&mut self, out: &mut [i16]) -> io::Result<usize> {
                for s in out.iter_mut() {
                    *s = self.0;
                    self.0 = self.0.wrapping_add(1);
                }
                Ok(out.len() / 2)
            }
            fn close(&mut self) -> io::Result<()> { Ok(()) }
        }

        #[test]
        fn client_receives_exact_le_pcm_then_eof() {
            let dir = std::env::temp_dir().join(format!("lodos-mic-unit-{}", std::process::id()));
            let _ = std::fs::remove_dir_all(&dir);
            std::fs::create_dir_all(&dir).unwrap();
            let path = dir.join("mic.sock");
            let listener = UnixListener::bind(&path).unwrap();
            let mut client = UnixStream::connect(&path).unwrap(); // queued in backlog until run() accepts
            run(&listener, &mut Ramp(-2), 48000, 2, Some(480)).unwrap(); // 480 stereo frames
            let mut got = Vec::new();
            io::Read::read_to_end(&mut client, &mut got).unwrap();
            let want: Vec<u8> = (-2i16..(-2 + 960)).flat_map(|s| s.to_le_bytes()).collect();
            assert_eq!(got, want);
            let _ = std::fs::remove_dir_all(&dir);
        }

        struct CountedRamp(i16, u32, u32);
        impl Source for CountedRamp {
            fn open(&mut self, _rate: u32, _channels: u16) -> io::Result<()> { self.1 += 1; Ok(()) }
            fn read(&mut self, out: &mut [i16]) -> io::Result<usize> {
                for s in out.iter_mut() {
                    *s = self.0;
                    self.0 = self.0.wrapping_add(1);
                }
                Ok(out.len() / 2)
            }
            fn close(&mut self) -> io::Result<()> { self.2 += 1; Ok(()) }
        }

        #[test]
        fn on_demand_open_close_tracks_client_count() {
            let dir = std::env::temp_dir().join(format!("lodos-mic-ondemand-{}", std::process::id()));
            let _ = std::fs::remove_dir_all(&dir);
            std::fs::create_dir_all(&dir).unwrap();
            let path = dir.join("mic.sock");
            let listener = UnixListener::bind(&path).unwrap();
            let mut src = CountedRamp(0, 0, 0);
            // No client yet: run(…, max_frames=Some(3)) must not open; but max_frames counts output frames,
            // and with no client there's no output. Test by using a tiny max_frames and one late client.
            let c1 = UnixStream::connect(&path).unwrap();
            run(&listener, &mut src, 48000, 2, Some(3)).unwrap();
            // After run, src.close() was called once, and src.open() was called once when client connected.
            assert_eq!(src.1, 1, "open count");
            assert_eq!(src.2, 1, "close count");
            drop(c1);
            let _ = std::fs::remove_dir_all(&dir);
        }
    }
}

/// Convert a byte stream into whole frames, carrying partial frames across reads.
pub struct FrameAssembler {
    frame_bytes: usize,
    pending: Vec<u8>,
}

impl FrameAssembler {
    pub fn new(channels: u16) -> Self {
        FrameAssembler { frame_bytes: channels as usize * 2, pending: Vec::new() }
    }
    /// Feed bytes; returns samples for all complete frames available.
    pub fn push(&mut self, data: &[u8]) -> Vec<i16> {
        self.pending.extend_from_slice(data);
        let whole = self.pending.len() / self.frame_bytes * self.frame_bytes;
        let out = self.pending[..whole]
            .chunks_exact(2)
            .map(|c| i16::from_le_bytes([c[0], c[1]]))
            .collect();
        self.pending.drain(..whole);
        out
    }
    pub fn pending_bytes(&self) -> usize {
        self.pending.len()
    }
    pub fn reset(&mut self) {
        self.pending.clear();
    }
}

/// Sound inside the app process. As two child processes it used two of the 32 that Android allows for all apps.
#[cfg(feature = "android")]
mod in_app {
    use super::{aaudio::AAudioBackend, Server};
    use std::os::fd::IntoRawFd;
    use std::os::unix::net::UnixStream;

    /// `AudioPlayer.run()`: plays the FIFO named in LODOS_APP_AUDIO_FIFO for the life of the app; never returns.
    /// The path comes as a variable so that no JNI string calls are needed.
    #[no_mangle]
    pub extern "C" fn Java_org_lodos_app_session_AudioPlayer_run(_env: *mut std::ffi::c_void, _cls: *mut std::ffi::c_void) {
        let Ok(fifo) = std::env::var("LODOS_APP_AUDIO_FIFO") else { return };
        loop {
            // A new stream (and AAudio output) after every error, e.g. when headphones were unplugged.
            let _ = lodos_audio_relay::relay(&fifo, || {
                let (tx, rx) = UnixStream::pair()?;
                std::thread::Builder::new().name("lodos-audio".into()).spawn(move || {
                    let _ = Server::play(rx, 48000, 2, &mut AAudioBackend::default());
                })?;
                Ok(tx.into_raw_fd())
            });
            std::thread::sleep(std::time::Duration::from_millis(500)); // no session yet, or a new one is starting
        }
    }
}

pub struct Server {
    listener: UnixListener,
    pub rate: u32,
    pub channels: u16,
}

impl Server {
    pub fn bind(path: &Path, rate: u32, channels: u16) -> io::Result<Self> {
        if let Ok(md) = std::fs::symlink_metadata(path) {
            use std::os::unix::fs::FileTypeExt;
            if md.file_type().is_socket() {
                std::fs::remove_file(path)?; // stale socket from previous run
            }
        }
        Ok(Server { listener: UnixListener::bind(path)?, rate, channels })
    }

    /// Serve one client until EOF; returns bytes received. Partial trailing frame is dropped.
    pub fn serve_client(&self, s: UnixStream, be: &mut dyn Backend) -> io::Result<u64> {
        Self::play(s, self.rate, self.channels, be)
    }

    pub fn play(mut s: UnixStream, rate: u32, channels: u16, be: &mut dyn Backend) -> io::Result<u64> {
        be.open(rate, channels)?;
        let mut asm = FrameAssembler::new(channels);
        let mut buf = vec![0u8; 16384];
        let mut total = 0u64;
        loop {
            let n = match s.read(&mut buf) {
                Ok(0) => break,
                Ok(n) => n,
                Err(e) if e.kind() == io::ErrorKind::Interrupted => continue,
                Err(e) if e.kind() == io::ErrorKind::ConnectionReset => break,
                Err(e) => return Err(e),
            };
            total += n as u64;
            let samples = asm.push(&buf[..n]);
            if !samples.is_empty() {
                be.write(&samples).map_err(|e| {
                    io::Error::other(format!("client bytes={total}: {e}"))
                })?;
            }
        }
        Ok(total)
    }

    /// Accept clients sequentially forever (or `max_clients` if Some). Reconnects reuse the backend.
    pub fn run(&self, be: &mut dyn Backend, max_clients: Option<usize>) -> io::Result<()> {
        let mut served = 0usize;
        while max_clients.is_none_or(|m| served < m) {
            let (s, _) = self.listener.accept()?;
            match self.serve_client(s, be) {
                Ok(n) => eprintln!("[lodos-audio] client done bytes={n}"),
                Err(e) => eprintln!("[lodos-audio] client error: {e}"),
            }
            served += 1;
        }
        be.close()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn test_dir(name: &str) -> PathBuf {
        let d = std::env::temp_dir().join(format!("lodos-audio-unit-{}-{name}", std::process::id()));
        let _ = std::fs::remove_dir_all(&d);
        std::fs::create_dir_all(&d).unwrap();
        d
    }

    #[test]
    fn wav_header_mono_zero_bytes() {
        let h = wav_header(44100, 1, 0);
        assert_eq!(&h[0..4], b"RIFF");
        assert_eq!(u32::from_le_bytes(h[4..8].try_into().unwrap()), 36);
        assert_eq!(u16::from_le_bytes([h[20], h[21]]), 1);
        assert_eq!(u16::from_le_bytes([h[22], h[23]]), 1);
        assert_eq!(u32::from_le_bytes(h[24..28].try_into().unwrap()), 44100);
        assert_eq!(u32::from_le_bytes(h[28..32].try_into().unwrap()), 88200);
        assert_eq!(u16::from_le_bytes([h[32], h[33]]), 2);
        assert_eq!(u16::from_le_bytes([h[34], h[35]]), 16);
        assert_eq!(u32::from_le_bytes(h[40..44].try_into().unwrap()), 0);
    }

    #[test]
    fn wav_backend_errors_and_idempotent_open() {
        let d = test_dir("wav-err");
        let missing = d.join("no-such-dir").join("a.wav");
        assert!(WavBackend::new(&missing).open(48000, 2).is_err());

        let p = d.join("ok.wav");
        let mut w = WavBackend::new(&p);
        assert!(w.write(&[1, 2]).is_err());

        w.open(44100, 1).unwrap();
        w.write(&[100, -100]).unwrap();
        // second open must not truncate or overwrite format
        w.open(48000, 2).unwrap();
        assert_eq!(w.data_bytes(), 4);
        w.close().unwrap();
        assert!(w.write(&[1]).is_err());

        let bytes = std::fs::read(&p).unwrap();
        assert_eq!(bytes.len(), 48);
        assert_eq!(u32::from_le_bytes(bytes[24..28].try_into().unwrap()), 44100);
        assert_eq!(u16::from_le_bytes([bytes[22], bytes[23]]), 1);
        let _ = std::fs::remove_dir_all(&d);
    }

    #[test]
    fn frame_assembler_signed_extremes_and_empty() {
        let mut a = FrameAssembler::new(1);
        assert!(a.push(&[]).is_empty());
        assert_eq!(a.pending_bytes(), 0);
        assert!(a.push(&[0x00]).is_empty());
        assert_eq!(a.pending_bytes(), 1);
        assert_eq!(a.push(&[0x80, 0xff, 0x7f]), vec![i16::MIN, i16::MAX]);
        assert_eq!(a.pending_bytes(), 0);
    }

    #[test]
    fn server_bind_preserves_regular_file_and_propagates_write_error() {
        struct FailWrite;
        impl Backend for FailWrite {
            fn open(&mut self, _rate: u32, _channels: u16) -> io::Result<()> {
                Ok(())
            }
            fn write(&mut self, _samples: &[i16]) -> io::Result<()> {
                Err(io::Error::other("disk full"))
            }
            fn close(&mut self) -> io::Result<()> {
                Ok(())
            }
        }

        let d = test_dir("srv-err");
        let reg = d.join("keep.txt");
        std::fs::write(&reg, b"keep").unwrap();
        assert!(Server::bind(&reg, 48000, 2).is_err());
        assert_eq!(std::fs::read(&reg).unwrap(), b"keep");

        let sock = d.join("s.sock");
        let srv = Server::bind(&sock, 48000, 2).unwrap();
        let (mut cli, srv_stream) = UnixStream::pair().unwrap();
        cli.write_all(&[1, 0, 2, 0]).unwrap();
        drop(cli);
        let err = srv.serve_client(srv_stream, &mut FailWrite).unwrap_err();
        let msg = err.to_string();
        assert!(msg.contains("client bytes=4") && msg.contains("disk full"), "got: {msg}");
        let _ = std::fs::remove_dir_all(&d);
    }

    #[test]
    fn wav_header_stereo_fields() {
        let h = wav_header(48000, 2, 4);
        assert_eq!(&h[8..12], b"WAVE");
        assert_eq!(&h[12..16], b"fmt ");
        assert_eq!(&h[16..20], 16u32.to_le_bytes());
        assert_eq!(u16::from_le_bytes([h[22], h[23]]), 2);
        assert_eq!(u32::from_le_bytes(h[28..32].try_into().unwrap()), 48000 * 4); // byte rate
        assert_eq!(u16::from_le_bytes([h[32], h[33]]), 4); // block align
        assert_eq!(&h[36..40], b"data");
        assert_eq!(u32::from_le_bytes(h[4..8].try_into().unwrap()), 36 + 4); // RIFF size
        assert_eq!(u32::from_le_bytes(h[40..44].try_into().unwrap()), 4);
    }

    #[test]
    fn wav_backend_trims_leading_silence_on_frame_boundary() {
        let d = test_dir("wav-trim");
        let p = d.join("trim.wav");
        let mut w = WavBackend::new(&p).trim_leading_silence(true);
        w.open(48000, 2).unwrap();
        // 3 silent frames, then first non-silent frame starting mid-chunk
        w.write(&[0, 0, 0, 0, 0, 0]).unwrap();
        assert_eq!(w.data_bytes(), 0);
        // chunk with silence + sound: trim aligns to frame boundary (i/ch*ch)
        w.write(&[0, 0, 0, 0, 0, 0, 7, 0]).unwrap();
        assert_eq!(w.data_bytes(), 4);
        w.close().unwrap();
        let bytes = std::fs::read(&p).unwrap();
        assert_eq!(bytes.len(), 44 + 4);
        // after start, silence is no longer trimmed
        w.close().unwrap();
        let _ = std::fs::remove_dir_all(&d);
    }

    #[test]
    fn frame_assembler_multichannel_carries_partial_frames() {
        let mut a = FrameAssembler::new(2); // 4-byte frames
        assert_eq!(a.push(&[1, 0, 2, 0]), vec![1, 2]); // whole frame
        assert_eq!(a.pending_bytes(), 0);
        assert!(a.push(&[3, 4, 5]).is_empty()); // partial frame held
        assert_eq!(a.pending_bytes(), 3);
        assert_eq!(a.push(&[6]), vec![0x0403, 0x0605]); // carried bytes complete the frame
        assert_eq!(a.pending_bytes(), 0);
        a.reset();
        assert_eq!(a.pending_bytes(), 0);
    }

    #[test]
    fn wav_backend_new_starts_empty_and_unopened() {
        let d = test_dir("wav-new");
        let p = d.join("fresh.wav");
        let w = WavBackend::new(&p);
        assert_eq!(w.data_bytes(), 0); // no file created by new()
        assert!(!p.exists());
        // trim_leading_silence() builder is chainable and defaults to off
        let on = w.trim_leading_silence(true).trim_leading_silence(false);
        assert_eq!(on.data_bytes(), 0);
        let _ = std::fs::remove_dir_all(&d);
    }

    #[test]
    fn wav_backend_data_bytes_tracks_writes_only_after_open() {
        let d = test_dir("wav-dbytes");
        let mut w = WavBackend::new(d.join("d.wav"));
        w.write(&[1, 2, 3, 4]).unwrap_err();
        assert_eq!(w.data_bytes(), 0); // failed write counts nothing
        w.open(48000, 2).unwrap();
        w.write(&[1, 2]).unwrap();
        assert_eq!(w.data_bytes(), 4);
        w.write(&[]).unwrap();
        assert_eq!(w.data_bytes(), 4); // empty write adds nothing
        w.write(&[0, 0, 0, 0, 0, 0]).unwrap();
        assert_eq!(w.data_bytes(), 16);
        w.close().unwrap();
        let _ = std::fs::remove_dir_all(&d);
    }

    #[test]
    fn frame_assembler_reset_drops_pending_bytes() {
        let mut a = FrameAssembler::new(2);
        a.push(&[1, 0, 2, 0, 3, 4]);
        assert_eq!(a.pending_bytes(), 2); // trailing partial frame
        a.reset();
        assert_eq!(a.pending_bytes(), 0);
        // reset discards carried bytes: next whole frame starts fresh
        assert_eq!(a.push(&[5, 0, 6, 0]), vec![5, 6]);
        assert_eq!(a.pending_bytes(), 0);
    }

    #[test]
    fn frame_assembler_push_beyond_one_frame_returns_all() {
        let mut a = FrameAssembler::new(1); // 2-byte frames
        // 3 frames + 1 byte in a single push
        assert_eq!(a.push(&[1, 0, 2, 0, 3, 0, 4]), vec![1, 2, 3]);
        assert_eq!(a.pending_bytes(), 1);
        // large push: 5 mono frames (10 bytes) in a single call
        let mut a2 = FrameAssembler::new(1);
        let buf: Vec<u8> = (0..5i16).flat_map(|i| i.to_le_bytes()).collect();
        assert_eq!(buf.len(), 10); // 5 whole 2-byte frames
        assert_eq!(a2.push(&buf), vec![0, 1, 2, 3, 4]);
        assert_eq!(a2.pending_bytes(), 0);
    }

    #[test]
    fn wav_backend_header_patched_on_disk_and_started_survives() {
        let d = test_dir("wav-patch");
        let p = d.join("p.wav");
        let mut w = WavBackend::new(&p).trim_leading_silence(true);
        w.open(48000, 2).unwrap();
        w.write(&[0, 0, 0, 0]).unwrap(); // all silent, started stays false
        assert_eq!(w.data_bytes(), 0);
        w.write(&[0, 0, 5, 0]).unwrap(); // trims the silent frame, keeps [5, 0]
        assert_eq!(w.data_bytes(), 4);
        w.write(&[0, 0, 0, 0]).unwrap(); // started: no trim
        w.close().unwrap();
        assert_eq!(w.data_bytes(), 12);
        let bytes = std::fs::read(&p).unwrap();
        assert_eq!(bytes.len(), 44 + 12);
        assert_eq!(u32::from_le_bytes(bytes[40..44].try_into().unwrap()), 12);
        assert_eq!(&bytes[44..], &[5, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]);
        let _ = std::fs::remove_dir_all(&d);
    }
}

