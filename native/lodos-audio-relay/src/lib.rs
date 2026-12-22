// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
use std::{
    ffi::CString,
    io, thread,
    time::{Duration, Instant},
};

#[derive(Debug, PartialEq, Eq)]
pub struct Args {
    pub fifo: String,
    pub sock: String,
}

pub fn parse_args<I, S>(it: I) -> Result<Args, String>
where
    I: IntoIterator<Item = S>,
    S: Into<String>,
{
    let mut it = it.into_iter().map(Into::into);
    let _program = it.next();
    let mut fifo = None;
    let mut sock = None;
    while let Some(arg) = it.next() {
        match arg.as_str() {
            "--fifo" => fifo = Some(it.next().ok_or("missing value for --fifo")?),
            "--sock" => sock = Some(it.next().ok_or("missing value for --sock")?),
            "-h" | "--help" => {
                return Err("usage: lodos-audio-relay --fifo <path> --sock <path|@abstract>".into())
            }
            _ => return Err(format!("unknown argument: {arg}")),
        }
    }
    Ok(Args {
        fifo: fifo.ok_or("missing --fifo")?,
        sock: sock.ok_or("missing --sock")?,
    })
}

fn sockaddr(name: &str) -> io::Result<(libc::sockaddr_un, libc::socklen_t)> {
    let mut addr: libc::sockaddr_un = unsafe { std::mem::zeroed() };
    addr.sun_family = libc::AF_UNIX as libc::sa_family_t;
    let bytes = name.as_bytes();
    let abstract_name = bytes.first() == Some(&b'@');
    let (offset, data) = if abstract_name {
        (1, &bytes[1..])
    } else {
        (0, bytes)
    };
    if data.is_empty() || offset + data.len() + usize::from(!abstract_name) > addr.sun_path.len() {
        return Err(io::Error::new(
            io::ErrorKind::InvalidInput,
            "unix socket name too long or empty",
        ));
    }
    for (i, byte) in data.iter().enumerate() {
        addr.sun_path[offset + i] = *byte as libc::c_char;
    }
    let len = (std::mem::size_of::<libc::sa_family_t>()
        + offset
        + data.len()
        + usize::from(!abstract_name)) as libc::socklen_t;
    Ok((addr, len))
}

fn open_socket(name: &str) -> io::Result<libc::c_int> {
    let (addr, len) = sockaddr(name)?;
    let fd = unsafe {
        libc::socket(
            libc::AF_UNIX,
            libc::SOCK_STREAM | libc::SOCK_NONBLOCK | libc::SOCK_CLOEXEC,
            0,
        )
    };
    if fd < 0 {
        return Err(io::Error::last_os_error());
    }
    let rc = unsafe { libc::connect(fd, &addr as *const _ as *const libc::sockaddr, len) };
    if rc == 0 {
        return Ok(fd);
    }
    let e = io::Error::last_os_error();
    if e.kind() == io::ErrorKind::WouldBlock || e.raw_os_error() == Some(libc::EINPROGRESS) {
        Ok(fd)
    } else {
        unsafe {
            libc::close(fd);
        }
        Err(e)
    }
}

fn connected(fd: libc::c_int) -> bool {
    let mut err: libc::c_int = 0;
    let mut len = std::mem::size_of_val(&err) as libc::socklen_t;
    unsafe {
        libc::getsockopt(
            fd,
            libc::SOL_SOCKET,
            libc::SO_ERROR,
            &mut err as *mut _ as *mut _,
            &mut len,
        ) == 0
            && err == 0
    }
}

fn reconnect_at(now: Instant) -> Instant {
    now + Duration::from_millis(200)
}

/// Waits for `events` on `fd`; returns the ready events (0 = timeout or interrupted). `timeout_ms` < 0 blocks.
pub fn wait(fd: libc::c_int, events: libc::c_short, timeout_ms: libc::c_int) -> libc::c_short {
    let mut pfd = libc::pollfd {
        fd,
        events,
        revents: 0,
    };
    if unsafe { libc::poll(&mut pfd, 1, timeout_ms) } > 0 {
        pfd.revents
    } else {
        0
    }
}

/// Sends one PCM chunk. A chunk the host has no room for is dropped whole (keeps latency bounded), but a
/// chunk that was sent in part is finished: a cut inside a frame would shift the channels for good.
fn send_chunk(fd: libc::c_int, data: &[u8]) -> io::Result<()> {
    let mut done = 0;
    while done < data.len() {
        let rest = &data[done..];
        let sent = unsafe {
            libc::send(
                fd,
                rest.as_ptr() as *const _,
                rest.len(),
                libc::MSG_NOSIGNAL | libc::MSG_DONTWAIT,
            )
        };
        if sent >= 0 {
            done += sent as usize;
            continue;
        }
        let e = io::Error::last_os_error();
        match e.raw_os_error() {
            Some(libc::EINTR) => {}
            Some(libc::EAGAIN) if done == 0 => return Ok(()),
            Some(libc::EAGAIN) => {
                if wait(fd, libc::POLLOUT, 500) == 0 {
                    return Err(io::Error::from(io::ErrorKind::TimedOut));
                }
            }
            _ => return Err(e),
        }
    }
    Ok(())
}

pub fn run(args: &Args) -> io::Result<()> {
    relay(&args.fifo, || match open_socket(&args.sock) {
        Ok(fd) if wait(fd, libc::POLLOUT, 200) != 0 && connected(fd) => Ok(fd),
        Ok(fd) => {
            unsafe {
                libc::close(fd);
            }
            Err(io::Error::from(io::ErrorKind::TimedOut))
        }
        Err(e) => Err(e),
    })
}

/// True when `path` no longer names the open FIFO: a new session made a new one.
pub fn replaced(input: libc::c_int, path: &CString) -> bool {
    let mut old: libc::stat = unsafe { std::mem::zeroed() };
    let mut new: libc::stat = unsafe { std::mem::zeroed() };
    unsafe {
        libc::fstat(input, &mut old) != 0
            || libc::stat(path.as_ptr(), &mut new) != 0
            || (old.st_dev, old.st_ino) != (new.st_dev, new.st_ino)
    }
}

/// Copies the FIFO to the stream socket `connect` returns. Ends with Ok when the FIFO was replaced.
pub fn relay(path: &str, mut connect: impl FnMut() -> io::Result<libc::c_int>) -> io::Result<()> {
    let fifo = CString::new(path.as_bytes())
        .map_err(|_| io::Error::new(io::ErrorKind::InvalidInput, "FIFO path contains NUL"))?;
    let input = unsafe {
        libc::open(
            fifo.as_ptr(),
            libc::O_RDONLY | libc::O_NONBLOCK | libc::O_CLOEXEC,
        )
    };
    if input < 0 {
        return Err(io::Error::last_os_error());
    }
    let mut socket = -1;
    let mut retry_at = Instant::now();
    let mut buf = [0u8; 8192];
    loop {
        // Wakes every 2 s while nothing plays: a FIFO that was deleted before anyone wrote to it gives no event at all.
        let ready = wait(input, libc::POLLIN, 2000);
        if ready & libc::POLLIN == 0 {
            if replaced(input, &fifo) {
                unsafe {
                    libc::close(input);
                    if socket >= 0 {
                        libc::close(socket);
                    }
                }
                return Ok(());
            }
            if ready != 0 {
                // POLLHUP without data: no writer yet (or pulse is restarting); poll would return at once.
                thread::sleep(Duration::from_millis(200));
            }
            continue;
        }
        let n = unsafe { libc::read(input, buf.as_mut_ptr() as *mut _, buf.len()) };
        if n < 0 {
            let e = io::Error::last_os_error();
            if e.raw_os_error() != Some(libc::EAGAIN) && e.raw_os_error() != Some(libc::EINTR) {
                unsafe {
                    libc::close(input);
                }
                return Err(e);
            }
            continue;
        }
        if socket < 0 && Instant::now() >= retry_at {
            match connect() {
                Ok(fd) => socket = fd,
                Err(_) => retry_at = reconnect_at(Instant::now()),
            }
        }
        if socket >= 0 && send_chunk(socket, &buf[..n as usize]).is_err() {
            unsafe {
                libc::close(socket);
            }
            socket = -1;
            retry_at = reconnect_at(Instant::now());
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A FIFO left by the last session is replaced before anything was written to it (no sound on the phone, 2026-12-22).
    #[test]
    fn notices_a_fifo_replaced_without_any_writer() {
        let path = std::env::temp_dir().join(format!("lodos-relay-{}", std::process::id()));
        let c = CString::new(path.to_str().unwrap()).unwrap();
        assert_eq!(unsafe { libc::mkfifo(c.as_ptr(), 0o600) }, 0);
        let (tx, rx) = std::sync::mpsc::channel();
        let p = path.to_str().unwrap().to_string();
        thread::spawn(move || tx.send(relay(&p, || Err(io::Error::other("unused"))).is_ok()));
        thread::sleep(Duration::from_millis(300));
        std::fs::remove_file(&path).unwrap();
        assert_eq!(unsafe { libc::mkfifo(c.as_ptr(), 0o600) }, 0);
        let ended = rx.recv_timeout(Duration::from_secs(5));
        std::fs::remove_file(&path).unwrap();
        assert_eq!(ended, Ok(true));
    }

    #[test]
    fn parses_required_arguments() {
        assert_eq!(
            parse_args(["relay", "--fifo", "/tmp/f", "--sock", "@audio"]).unwrap(),
            Args {
                fifo: "/tmp/f".into(),
                sock: "@audio".into()
            }
        );
        assert!(parse_args(["relay", "--fifo", "/tmp/f"]).is_err());
        assert!(parse_args(["relay", "--bad"]).is_err());
    }
    #[test]
    fn socket_names_support_filesystem_and_abstract() {
        assert!(sockaddr("/tmp/audio.sock").is_ok());
        assert!(sockaddr("@audio").is_ok());
        assert!(sockaddr("").is_err());
    }
    #[test]
    fn parse_args_reports_missing_values_and_help() {
        assert_eq!(
            parse_args(["relay", "--fifo"]).unwrap_err(),
            "missing value for --fifo"
        );
        assert_eq!(
            parse_args(["relay", "--sock", "@a"]).unwrap_err(),
            "missing --fifo"
        );
        assert!(parse_args(["relay", "--help"])
            .unwrap_err()
            .starts_with("usage:"));
        assert!(parse_args(["relay", "--fifo", "", "--sock", "s"]).is_ok());
    }
    #[test]
    fn sockaddr_rejects_empty_abstract_and_overlong_names() {
        assert!(sockaddr("@").is_err());
        let too_long_fs = format!("/tmp/{}", "x".repeat(200));
        assert!(sockaddr(&too_long_fs).is_err());
        // Filesystem names need a NUL terminator: max len() is sun_path.len() - 1.
        // Abstract names skip the leading '@' and need no NUL: max len() is sun_path.len().
        let max =
            std::mem::size_of::<libc::sockaddr_un>() - std::mem::size_of::<libc::sa_family_t>() - 1;
        assert!(sockaddr(&"x".repeat(max)).is_ok());
        assert!(sockaddr(&format!("@{}", "y".repeat(max + 1))).is_err());
        assert!(sockaddr(&format!("@{}", "y".repeat(max + 2))).is_err());
    }
    #[test]
    fn reconnect_retry_is_bounded_and_repeatable() {
        let failed_at = Instant::now();
        let retry_at = reconnect_at(failed_at);
        assert!(retry_at > failed_at);
        assert_eq!(
            retry_at.duration_since(failed_at),
            Duration::from_millis(200)
        );
    }
    #[test]
    fn open_socket_handles_invalid_path() {
        // Use a non-existent path
        let fd = open_socket("/tmp/lodos-test-socket-nonexistent-XXXXXX");
        // Should fail because file doesn't exist
        assert!(fd.is_err());
    }
    #[test]
    fn connected_rejects_invalid_fd() {
        assert!(!connected(-1));
        assert!(!connected(9999));
    }
    #[test]
    fn reconnect_at_adds_exact_delay() {
        let now = Instant::now();
        let later = reconnect_at(now);
        assert_eq!(later.duration_since(now), Duration::from_millis(200));
    }
    #[test]
    fn relay_extra_parse_args_without_arguments() {
        assert_eq!(
            parse_args(std::iter::empty::<&str>()).unwrap_err(),
            "missing --fifo"
        );
        assert_eq!(
            parse_args(["relay", "--fifo", "/tmp/f", "--sock"]).unwrap_err(),
            "missing value for --sock"
        );
        assert_eq!(
            parse_args(["relay", "--bogus"]).unwrap_err(),
            "unknown argument: --bogus"
        );
    }
    #[test]
    fn relay_extra_sockaddr_lengths_include_terminator() {
        let family = std::mem::size_of::<libc::sa_family_t>();
        let (_, fs_len) = sockaddr("/tmp/a.sock").unwrap();
        assert_eq!(fs_len as usize, family + "/tmp/a.sock".len() + 1);
        let (_, ab_len) = sockaddr("@ab").unwrap();
        assert_eq!(ab_len as usize, family + 1 + 2);
        let max =
            std::mem::size_of::<libc::sockaddr_un>() - std::mem::size_of::<libc::sa_family_t>() - 1;
        assert!(sockaddr(&"x".repeat(max + 1)).is_err());
    }

    fn pair() -> (libc::c_int, libc::c_int) {
        let mut fds = [0; 2];
        let rc = unsafe { libc::socketpair(libc::AF_UNIX, libc::SOCK_STREAM, 0, fds.as_mut_ptr()) };
        assert_eq!(rc, 0);
        (fds[0], fds[1])
    }

    #[test]
    fn full_socket_never_cuts_a_chunk() {
        let (tx, rx) = pair();
        // Nobody reads: chunks are accepted until the buffer is full, then dropped whole.
        let reader = thread::spawn(move || {
            thread::sleep(Duration::from_millis(100));
            let mut total = 0usize;
            let mut buf = [0u8; 65536];
            loop {
                let n = unsafe { libc::read(rx, buf.as_mut_ptr() as *mut _, buf.len()) };
                if n <= 0 {
                    break;
                }
                total += n as usize;
            }
            unsafe { libc::close(rx) };
            total
        });
        for _ in 0..500 {
            send_chunk(tx, &[7u8; 8192]).unwrap();
        }
        unsafe { libc::close(tx) };
        let total = reader.join().unwrap();
        assert!(total > 0);
        assert_eq!(total % 8192, 0);
    }

    #[test]
    fn closed_peer_is_an_error() {
        let (tx, rx) = pair();
        unsafe { libc::close(rx) };
        assert!(send_chunk(tx, &[0u8; 16]).is_err());
        unsafe { libc::close(tx) };
    }
}
