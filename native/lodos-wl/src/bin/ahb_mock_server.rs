// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
//! Mock AHB-WSI host server binary (`lodos-wl` side) for cross-language Rust<->C E2E tests.

use std::{
    env,
    ffi::CString,
    fs::File,
    io::{self, Write},
    mem,
    os::unix::{
        fs::FileExt,
        io::{AsFd, AsRawFd, BorrowedFd, FromRawFd, OwnedFd},
    },
    path::{Path, PathBuf},
    process::ExitCode,
    ptr,
    sync::{
        atomic::{AtomicUsize, Ordering},
        Arc,
    },
};

use lodos_wl::ahb_server::{serve, AhbConnection, PresentSink, PresentedFrame};

struct SeqpacketListener {
    fd: OwnedFd,
    path: PathBuf,
}

impl SeqpacketListener {
    fn bind(path: &Path) -> io::Result<Self> {
        let path_str = path.to_str().ok_or_else(|| {
            io::Error::new(
                io::ErrorKind::InvalidInput,
                "socket path is not valid UTF-8",
            )
        })?;
        let c_path = CString::new(path_str).map_err(|_| {
            io::Error::new(
                io::ErrorKind::InvalidInput,
                "socket path contains interior NUL",
            )
        })?;

        // Remove stale socket path if it exists.
        match std::fs::remove_file(path) {
            Ok(()) => {}
            Err(e) if e.kind() == io::ErrorKind::NotFound => {}
            Err(e) => return Err(e),
        }

        // SAFETY: `libc::socket` takes integer domain/type/protocol constants and returns a new fd or -1.
        let raw_fd =
            unsafe { libc::socket(libc::AF_UNIX, libc::SOCK_SEQPACKET | libc::SOCK_CLOEXEC, 0) };
        if raw_fd < 0 {
            return Err(io::Error::last_os_error());
        }
        // SAFETY: `raw_fd >= 0` is a newly opened descriptor owned exclusively by this wrapper.
        let fd = unsafe { OwnedFd::from_raw_fd(raw_fd) };

        // SAFETY: `sockaddr_un` is plain old data; zero-initialization produces a valid baseline struct.
        let mut addr: libc::sockaddr_un = unsafe { mem::zeroed() };
        addr.sun_family = libc::AF_UNIX as libc::sa_family_t;
        let bytes = c_path.as_bytes_with_nul();
        if bytes.len() > addr.sun_path.len() {
            return Err(io::Error::new(
                io::ErrorKind::InvalidInput,
                "socket path exceeds sun_path length",
            ));
        }
        // SAFETY: `bytes.len() <= addr.sun_path.len()`; copying UTF-8 bytes + NUL into `sun_path`.
        unsafe {
            ptr::copy_nonoverlapping(
                bytes.as_ptr() as *const libc::c_char,
                addr.sun_path.as_mut_ptr(),
                bytes.len(),
            );
        }

        let addr_len = (mem::size_of::<libc::sa_family_t>() + bytes.len()) as libc::socklen_t;
        // SAFETY: `fd` is a valid AF_UNIX socket and `addr` is populated for `addr_len` bytes.
        let rc = unsafe {
            libc::bind(
                fd.as_raw_fd(),
                (&addr as *const libc::sockaddr_un) as *const libc::sockaddr,
                addr_len,
            )
        };
        if rc != 0 {
            return Err(io::Error::last_os_error());
        }

        // SAFETY: `fd` is bound and ready to listen.
        if unsafe { libc::listen(fd.as_raw_fd(), 8) } != 0 {
            return Err(io::Error::last_os_error());
        }

        Ok(Self {
            fd,
            path: path.to_path_buf(),
        })
    }

    fn accept(&self) -> io::Result<OwnedFd> {
        loop {
            // SAFETY: null peer address pointers are permitted by `accept4`.
            let cfd = unsafe {
                libc::accept4(
                    self.fd.as_raw_fd(),
                    ptr::null_mut(),
                    ptr::null_mut(),
                    libc::SOCK_CLOEXEC,
                )
            };
            if cfd >= 0 {
                // SAFETY: `cfd >= 0` is a freshly accepted file descriptor owned by caller.
                return Ok(unsafe { OwnedFd::from_raw_fd(cfd) });
            }
            let err = io::Error::last_os_error();
            if err.kind() == io::ErrorKind::Interrupted {
                continue;
            }
            return Err(err);
        }
    }
}

impl Drop for SeqpacketListener {
    fn drop(&mut self) {
        let _ = std::fs::remove_file(&self.path);
    }
}

struct HexDumpSink {
    presented: Arc<AtomicUsize>,
}

impl PresentSink for HexDumpSink {
    fn present(&mut self, frame: PresentedFrame<'_>) -> Result<Option<OwnedFd>, i32> {
        let dup = frame.buffer.try_clone_fd().map_err(|_| libc::EIO)?;
        let file = File::from(dup);
        let mut head = [0u8; 16];
        let to_read = head.len().min(frame.buffer.size_bytes);
        if to_read > 0 {
            file.read_exact_at(&mut head[..to_read], 0)
                .map_err(|_| libc::EIO)?;
        }

        let mut hex = String::with_capacity(to_read * 2);
        for b in &head[..to_read] {
            let _ = std::fmt::Write::write_fmt(&mut hex, format_args!("{b:02x}"));
        }

        let mut out = io::stdout().lock();
        writeln!(out, "PRESENTED slot={} head={hex}", frame.slot_id).map_err(|_| libc::EIO)?;
        out.flush().map_err(|_| libc::EIO)?;

        self.presented.fetch_add(1, Ordering::Relaxed);
        Ok(None)
    }
}

struct Config {
    sock_path: PathBuf,
    max_presents: Option<usize>,
}

fn parse_args() -> Result<Config, String> {
    let mut args = env::args().skip(1);
    let mut sock_path: Option<PathBuf> = None;
    let mut max_presents: Option<usize> = None;

    while let Some(arg) = args.next() {
        match arg.as_str() {
            "--max-presents" => {
                let val = args
                    .next()
                    .ok_or_else(|| String::from("--max-presents requires a numeric value"))?;
                let parsed = val
                    .parse::<usize>()
                    .map_err(|_| format!("invalid --max-presents value: {val}"))?;
                max_presents = Some(parsed);
            }
            "--help" | "-h" => {
                return Err(String::from(
                    "usage: ahb-mock-server <socket_path> [--max-presents K]",
                ));
            }
            other if other.starts_with('-') => {
                return Err(format!("unknown flag: {other}"));
            }
            path => {
                if sock_path.is_some() {
                    return Err(format!("unexpected extra argument: {path}"));
                }
                sock_path = Some(PathBuf::from(path));
            }
        }
    }

    let sock_path = sock_path
        .ok_or_else(|| String::from("usage: ahb-mock-server <socket_path> [--max-presents K]"))?;
    Ok(Config {
        sock_path,
        max_presents,
    })
}

#[cfg(target_os = "linux")]
fn run(cfg: Config) -> Result<(), String> {
    use lodos_wl::ahb_pool::MemfdAllocator;
    let listener = SeqpacketListener::bind(&cfg.sock_path)
        .map_err(|e| format!("failed to bind {}: {e}", cfg.sock_path.display()))?;
    let presented = Arc::new(AtomicUsize::new(0));

    if cfg.max_presents == Some(0) {
        return Ok(());
    }

    loop {
        if let Some(limit) = cfg.max_presents {
            if presented.load(Ordering::Relaxed) >= limit {
                break;
            }
        }

        let client_fd = listener
            .accept()
            .map_err(|e| format!("accept failed: {e}"))?;
        let sink = HexDumpSink {
            presented: Arc::clone(&presented),
        };
        #[cfg(target_os = "linux")]
        {
            let mut conn = AhbConnection::with_defaults(MemfdAllocator, sink);
            let borrowed: BorrowedFd<'_> = client_fd.as_fd();
            if let Err(e) = serve(borrowed, &mut conn) {
                return Err(format!("session error: {e}"));
            }
        }
    }

    Ok(())
}

fn main() -> ExitCode {
    let cfg = match parse_args() {
        Ok(c) => c,
        Err(msg) => {
            eprintln!("{msg}");
            return ExitCode::from(2);
        }
    };
    #[cfg(target_os = "linux")]
    {
        if let Err(err) = run(cfg) {
            eprintln!("ahb-mock-server: {err}");
            return ExitCode::FAILURE;
        }
    }
    #[cfg(not(target_os = "linux"))]
    {
        eprintln!("ahb-mock-server: not supported on non-Linux targets");
        return ExitCode::FAILURE;
    }
    ExitCode::SUCCESS
}
