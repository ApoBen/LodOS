// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
//! AHB-WSI SOCK_SEQPACKET listener for lodos-wl (T220-4 wiring).

#![cfg(unix)]

use std::{
    env,
    ffi::CString,
    io,
    os::unix::io::{AsFd, AsRawFd, FromRawFd, OwnedFd},
    path::{Path, PathBuf},
    sync::{
        atomic::{AtomicUsize, Ordering},
        Arc, OnceLock,
    },
    thread::{self, JoinHandle},
};

#[cfg(any(target_os = "linux", target_os = "android"))]
// bionic is linux too: AHB serve + allocators must build on the phone
use crate::ahb_pool::MemfdAllocator;
use crate::ahb_server::{serve, AhbConnection, PresentSink, PresentedFrame};

/// Counter for AHB_WSI_CONN debug messages.
static CONN_COUNTER: AtomicUsize = AtomicUsize::new(0);

/// Count of presented frames for AHB_WSI_PRESENT debug logging.
static PRESENTED_COUNT: AtomicUsize = AtomicUsize::new(0);

/// Checksum log cadence in frames (LODOS_AHB_WSI_SUM_EVERY, default 60 = T257).
fn sum_interval_from(value: Option<&str>) -> usize {
    value
        .and_then(|v| v.parse().ok())
        .filter(|&n| n > 0)
        .unwrap_or(60)
}

fn sum_interval() -> usize {
    static EVERY: OnceLock<usize> = OnceLock::new();
    *EVERY.get_or_init(|| sum_interval_from(env::var("LODOS_AHB_WSI_SUM_EVERY").ok().as_deref()))
}

/// Reads a slot as tight `width*4` rows via mmap (works for memfd and udmabuf; udmabuf has no pread).
pub fn read_slot(buf: &crate::ahb_pool::AllocatedBuffer) -> io::Result<Vec<u8>> {
    let stride = buf.stride_bytes as usize;
    let row = (buf.width as usize * 4).min(stride);
    let len = stride
        .checked_mul(buf.height as usize)
        .ok_or_else(|| io::Error::new(io::ErrorKind::InvalidInput, "slot size overflow"))?;
    if len == 0 {
        return Ok(Vec::new());
    }
    // SAFETY: read-only shared mapping of an fd we own; unmapped before return.
    let p = unsafe {
        libc::mmap(
            std::ptr::null_mut(),
            len,
            libc::PROT_READ,
            libc::MAP_SHARED,
            buf.as_fd().as_raw_fd(),
            0,
        )
    };
    if p == libc::MAP_FAILED {
        return Err(io::Error::last_os_error());
    }
    // T289: dma-buf CPU access bracket; ENOTTY (memfd) ignored.
    let sync = |flags: u64| unsafe {
        libc::ioctl(
            buf.as_fd().as_raw_fd(),
            0x4008_6200u32 as libc::Ioctl,
            &flags,
        )
    };
    sync(1); // START|READ
             // SAFETY: `p` maps `len` readable bytes.
    let src = unsafe { std::slice::from_raw_parts(p as *const u8, len) };
    let mut out = Vec::with_capacity(row * buf.height as usize);
    for y in 0..buf.height as usize {
        out.extend_from_slice(&src[y * stride..y * stride + row]);
    }
    sync(4 | 1); // END|READ
    unsafe { libc::munmap(p, len) };
    Ok(out)
}

/// FNV-1a 64-bit checksum over a presented AHB buffer slot's pixel data (T257).
pub fn slot_checksum(buf: &crate::ahb_pool::AllocatedBuffer) -> std::io::Result<u64> {
    let mut hash: u64 = 0xcbf2_9ce4_8422_2325;
    for b in read_slot(buf)? {
        hash ^= u64::from(b);
        hash = hash.wrapping_mul(0x100000001b3);
    }
    Ok(hash)
}

/// T273: last presented slot (width, height, tight RGBA) re-drawn by headless recomposite.
#[cfg(feature = "headless")]
pub static AHB_OVERLAY: std::sync::Mutex<Option<(u32, u32, Vec<u8>)>> = std::sync::Mutex::new(None);
/// T273: headless framebuffer that presented slots are drawn into (set before `run_listener`).
#[cfg(feature = "headless")]
pub static AHB_FB: OnceLock<Arc<std::sync::Mutex<crate::Framebuffer>>> = OnceLock::new();

/// Draws a presented slot into the headless framebuffer at (0,0).
/// shortcut: assumes one fullscreen nested output (design phase 1); upgrade with surface_id -> layer lookup.
#[cfg(feature = "headless")]
fn composite_headless(buf: &crate::ahb_pool::AllocatedBuffer) {
    let Some(fb) = AHB_FB.get() else { return };
    let px = match read_slot(buf) {
        Ok(px) => px,
        Err(e) => return eprintln!("AHB_WSI_COMPOSITE err={e}"),
    };
    if let Ok(mut fb) = fb.lock() {
        fb.blit(0, 0, buf.width, buf.height, &px, true);
    }
    if let Ok(mut ov) = AHB_OVERLAY.lock() {
        *ov = Some((buf.width, buf.height, px));
    }
}

/// Simple sink that counts presented slots and releases immediately (T220-4 wiring).
#[derive(Clone)]
struct ImmediateReleaseSink {
    slot_counter: Arc<AtomicUsize>,
    /// T389: slots are AHardwareBuffers shown via ASurfaceControl instead of being dropped/copied.
    zc: bool,
}

/// App session on Android (no headless framebuffer, no test allocator overrides) uses real AHBs.
fn zero_copy_display() -> bool {
    cfg!(all(target_os = "android", not(feature = "headless")))
        && env::var_os("LODOS_AHB_DMAHEAP").is_none()
        && env::var_os("LODOS_AHB_UDMABUF").is_none()
}

impl PresentSink for ImmediateReleaseSink {
    fn present(&mut self, frame: PresentedFrame<'_>) -> Result<Option<OwnedFd>, i32> {
        let slot_id = frame.slot_id;
        let frame_num = PRESENTED_COUNT.fetch_add(1, Ordering::Relaxed);

        // Log every 60th frame as per T244 spec
        if frame_num > 0 && frame_num.is_multiple_of(60) {
            eprintln!("AHB_WSI_PRESENT slot={} frame={}", slot_id, frame_num);
        }

        // T257: checksum first presented frame of the process and every 60th (env-overridable) frame
        if !self.zc && frame_num.is_multiple_of(sum_interval()) {
            match slot_checksum(frame.buffer) {
                Ok(sum) => eprintln!("AHB_WSI_SUM slot={} sum={:016x}", slot_id, sum),
                Err(e) => eprintln!("AHB_WSI_SUM slot={} err={}", slot_id, e),
            }
        }

        #[cfg(feature = "headless")]
        composite_headless(frame.buffer);

        #[cfg(target_os = "android")]
        if self.zc {
            crate::note_guest_gpu_activity();
            crate::ahb_zc::present(frame.buffer, frame.acquire_fence)?;
            crate::note_frame_posted();
            crate::ahb_zc::count_frame();
        }

        // Release immediately (headless copies synchronously above)
        self.slot_counter.fetch_add(1, Ordering::Relaxed);
        Ok(None)
    }
}

/// Initializes and runs the AHB-WSI listener at a specific socket path.
///
/// Returns a JoinHandle that the caller can drop to shut down the listener.
pub fn run_listener_at(path: &Path) -> Result<JoinHandle<()>, String> {
    eprintln!("AHB_WSI_LISTEN {}", path.display());

    let listener = bind_listener(path)
        .map_err(|e| format!("failed to bind AHB socket {}: {}", path.display(), e))?;

    let sink = ImmediateReleaseSink {
        slot_counter: Arc::new(AtomicUsize::new(0)),
        zc: zero_copy_display(),
    };
    if !sink.zc && cfg!(target_os = "android") {
        crate::ahb_zc::fallback(
            "LODOS_AHB_DMAHEAP/UDMABUF or headless build overrides the AHB allocator",
        );
    }

    let handle = thread::Builder::new()
        .name("ahb-wsi-listener".into())
        .spawn(move || {
            loop {
                let fd = unsafe {
                    libc::accept4(
                        listener.as_raw_fd(),
                        std::ptr::null_mut(),
                        std::ptr::null_mut(),
                        libc::SOCK_CLOEXEC,
                    )
                };
                if fd < 0 {
                    if io::Error::last_os_error().raw_os_error() == Some(libc::EINTR) {
                        continue;
                    } else {
                        eprintln!("AHB_WSI_CONN accept failed: {}", io::Error::last_os_error());
                        break;
                    }
                }

                let conn_fd = unsafe { OwnedFd::from_raw_fd(fd) };
                let n = CONN_COUNTER.fetch_add(1, Ordering::SeqCst) + 1;
                eprintln!("AHB_WSI_CONN n={n}");

                #[cfg(any(target_os = "linux", target_os = "android"))]
                // bionic is linux too: AHB serve + allocators must build on the phone
                {
                    let res = if sink.zc {
                        #[cfg(target_os = "android")]
                        {
                            let mut conn = AhbConnection::with_defaults(
                                crate::ahb_zc::AhbAllocator,
                                sink.clone(),
                            );
                            serve(conn_fd.as_fd(), &mut conn)
                        }
                        #[cfg(not(target_os = "android"))]
                        unreachable!("zero_copy_display() is android-only")
                    } else {
                        let mut conn = AhbConnection::with_defaults(MemfdAllocator, sink.clone());
                        serve(conn_fd.as_fd(), &mut conn)
                    };
                    if let Err(e) = res {
                        eprintln!("AHB_WSI_CONN n={} session error: {}", n, e);
                    }
                }
            }
        })
        .map_err(|e| format!("spawn AHB listener thread: {e}"))?;

    Ok(handle)
}

/// Initializes and runs the AHB-WSI listener if LODOS_AHB_WSI_SOCK is set.
///
/// Returns immediately without blocking if the env var is not set.
pub fn run_listener() -> Result<Option<JoinHandle<()>>, String> {
    let sock_path = match env::var("LODOS_AHB_WSI_SOCK") {
        Ok(path) if !path.is_empty() => PathBuf::from(&path),
        Ok(_) | Err(_) => return Ok(None),
    };

    run_listener_at(&sock_path).map(Some)
}

/// Binds to a SOCK_SEQPACKET unix socket, removing any stale socket first.
fn bind_listener(path: &Path) -> io::Result<OwnedFd> {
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

    // Remove stale socket path if it exists
    let _ = std::fs::remove_file(path);

    // Bind with SOCK_SEQPACKET + SOCK_CLOEXEC
    let raw_fd =
        unsafe { libc::socket(libc::AF_UNIX, libc::SOCK_SEQPACKET | libc::SOCK_CLOEXEC, 0) };
    if raw_fd < 0 {
        return Err(io::Error::last_os_error());
    }
    let fd = unsafe { OwnedFd::from_raw_fd(raw_fd) };

    // SAFETY: `sockaddr_un` is plain old data; zero-initialization produces a valid baseline struct.
    let mut addr: libc::sockaddr_un = unsafe { std::mem::zeroed() };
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
        std::ptr::copy_nonoverlapping(
            bytes.as_ptr() as *const libc::c_char,
            addr.sun_path.as_mut_ptr(),
            bytes.len(),
        );
    }

    let mut addr_len = (std::mem::size_of::<libc::sa_family_t>() + bytes.len()) as libc::socklen_t;
    if path_str.starts_with('@') {
        // abstract name: the Android shell uid cannot create path sockets
        addr.sun_path[0] = 0;
        addr_len = (std::mem::size_of::<libc::sa_family_t>() + bytes.len() - 1) as libc::socklen_t;
    }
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

    // Listen with a small backlog (typically not hit in single-client tests)
    if unsafe { libc::listen(fd.as_raw_fd(), 8) } != 0 {
        return Err(io::Error::last_os_error());
    }

    Ok(fd)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::ahb_proto::{recv_msg, send_msg, AhbMsg, Opcode};
    use std::{os::unix::io::FromRawFd, thread, time::Duration};

    #[test]
    fn listener_accepts_one_session() {
        let sock_path =
            std::env::temp_dir().join(format!("ahb-listener-test-{}", std::process::id()));
        let _guard = DropGuard(&sock_path);

        // Start listener with run_listener_at (no env var)
        let _handle = run_listener_at(&sock_path).expect("listener should start");

        // Give listener a moment to start accepting
        thread::sleep(Duration::from_millis(10));

        // Connect with a SEQPACKET client
        let client_sock = unsafe {
            let fd = libc::socket(libc::AF_UNIX, libc::SOCK_SEQPACKET | libc::SOCK_CLOEXEC, 0);
            assert!(fd >= 0, "socket failed");
            OwnedFd::from_raw_fd(fd)
        };

        // Setup sockaddr_un
        let path_str = sock_path.to_str().expect("path is not valid UTF-8");
        let c_path = CString::new(path_str).expect("C string");
        let mut addr: libc::sockaddr_un = unsafe { std::mem::zeroed() };
        addr.sun_family = libc::AF_UNIX as libc::sa_family_t;
        let bytes = c_path.as_bytes_with_nul();
        assert!(bytes.len() <= addr.sun_path.len(), "socket path too long");
        unsafe {
            std::ptr::copy_nonoverlapping(
                bytes.as_ptr() as *const libc::c_char,
                addr.sun_path.as_mut_ptr(),
                bytes.len(),
            );
        }

        let addr_len = (std::mem::size_of::<libc::sa_family_t>() + bytes.len()) as libc::socklen_t;
        let rc = unsafe {
            libc::connect(
                client_sock.as_raw_fd(),
                (&addr as *const libc::sockaddr_un) as *const libc::sockaddr,
                addr_len,
            )
        };
        assert_eq!(rc, 0, "connect failed");

        // Send Hello
        let hello = AhbMsg::new(Opcode::Hello, 1);
        send_msg(client_sock.as_fd(), &hello, &[]).expect("send hello");

        // Wait for Hello reply
        let (reply, fds) = recv_msg(client_sock.as_fd()).expect("recv hello");
        assert_eq!(reply.opcode, Opcode::Hello);
        assert_eq!(reply.slot_id, 4, "should negotiate to max_slots=4");
        assert!(fds.is_empty());

        // Send AllocSlot for 3 slots
        for i in 0..3 {
            let mut alloc = AhbMsg::new(Opcode::AllocSlot, 10 + i);
            alloc.surface_id = 7;
            alloc.width = 16;
            alloc.height = 16;
            alloc.drm_fourcc = crate::ahb_proto::DRM_FORMAT_ABGR8888;
            send_msg(client_sock.as_fd(), &alloc, &[]).expect("send alloc");
            let (rep, _) = recv_msg(client_sock.as_fd()).expect("recv alloc");
            assert_eq!(rep.opcode, Opcode::AllocReply);
            assert_eq!(rep.slot_id, i);
            assert_eq!(rep.status, 0);
        }

        // Send Present for each slot
        for i in 0..3 {
            let mut present = AhbMsg::new(Opcode::Present, 100 + i);
            present.surface_id = 7;
            present.slot_id = i;
            send_msg(client_sock.as_fd(), &present, &[]).expect("send present");
            let (rel, _) = recv_msg(client_sock.as_fd()).expect("recv release");
            assert_eq!(rel.opcode, Opcode::Release);
            assert_eq!(rel.status, 0);
        }

        // Send FreeSlot for each slot
        for i in 0..3 {
            let mut free = AhbMsg::new(Opcode::FreeSlot, 200 + i);
            free.surface_id = 7;
            free.slot_id = i;
            send_msg(client_sock.as_fd(), &free, &[]).expect("send free");
        }

        drop(client_sock);

        // Do NOT join the listener (it loops forever)
    }

    #[test]
    fn listener_no_behavior_without_env() {
        let old = std::env::var("LODOS_AHB_WSI_SOCK");
        std::env::remove_var("LODOS_AHB_WSI_SOCK");

        let handle = run_listener().expect("should not error");
        assert!(handle.is_none(), "listener should not start without env");

        // Restore
        if let Ok(v) = old {
            std::env::set_var("LODOS_AHB_WSI_SOCK", v);
        }
    }

    #[test]
    fn bind_listener_abstract_name() {
        let name = format!("@lodos-ahb-test-{}", std::process::id());
        let l = bind_listener(Path::new(&name)).expect("abstract bind");
        let c =
            unsafe { libc::socket(libc::AF_UNIX, libc::SOCK_SEQPACKET | libc::SOCK_CLOEXEC, 0) };
        let mut a: libc::sockaddr_un = unsafe { std::mem::zeroed() };
        a.sun_family = libc::AF_UNIX as libc::sa_family_t;
        for (i, b) in name.bytes().enumerate().skip(1) {
            a.sun_path[i] = b as libc::c_char;
        }
        let len = (std::mem::size_of::<libc::sa_family_t>() + name.len()) as libc::socklen_t;
        let rc = unsafe { libc::connect(c, &a as *const _ as *const libc::sockaddr, len) };
        assert_eq!(rc, 0, "connect via abstract name");
        unsafe { libc::close(c) };
        drop(l);
    }

    #[test]
    fn sum_interval_parsing() {
        assert_eq!(sum_interval_from(None), 60);
        assert_eq!(sum_interval_from(Some("1")), 1);
        assert_eq!(sum_interval_from(Some("0")), 60);
        assert_eq!(sum_interval_from(Some("nope")), 60);
    }

    #[test]
    fn slot_checksum_matches_pattern() {
        let mut alloc = crate::ahb_pool::MemfdAllocator;
        let buf = crate::ahb_pool::BufferAllocator::alloc(
            &mut alloc,
            4,
            2,
            crate::ahb_proto::DRM_FORMAT_ABGR8888,
            0,
        )
        .expect("memfd alloc");

        // Row r byte i = (r*16+i) as u8, written at row offset r*stride
        let stride = buf.stride_bytes as usize;
        for r in 0..buf.height as usize {
            for i in 0..buf.width as usize * 4 {
                let b = (r * 16 + i) as u8;
                unsafe {
                    libc::pwrite(
                        buf.as_fd().as_raw_fd(),
                        &b as *const u8 as *const libc::c_void,
                        1,
                        ((r * stride) + i) as libc::off_t,
                    );
                }
            }
        }

        let sum = slot_checksum(&buf).expect("slot_checksum");

        // Expected FNV-1a over the same 2*16 pixel bytes
        let mut expected: u64 = 0xcbf2_9ce4_8422_2325;
        for r in 0..buf.height as usize {
            for i in 0..buf.width as usize * 4 {
                let b = (r * 16 + i) as u8;
                expected ^= u64::from(b);
                expected = expected.wrapping_mul(0x100000001b3);
            }
        }
        assert_eq!(sum, expected, "slot_checksum mismatch");
        println!("SLOT_SUM_OK {:016x}", sum);
    }

    #[test]
    fn sum_interval_from_ignores_invalid_values() {
        assert_eq!(sum_interval_from(Some("-5")), 60);
        assert_eq!(sum_interval_from(Some(" 5")), 60);
        assert_eq!(sum_interval_from(Some("")), 60);
        assert_eq!(sum_interval_from(Some(&usize::MAX.to_string())), usize::MAX);
        assert_eq!(sum_interval_from(Some("99999999999999999999999")), 60);
    }

    #[test]
    fn bind_listener_rejects_long_path() {
        let long = PathBuf::from(format!("/{}", "a".repeat(200)));
        let err = bind_listener(&long).expect_err("oversized path must fail");
        assert_eq!(err.kind(), io::ErrorKind::InvalidInput, "{err}");
    }

    #[test]
    fn bind_listener_rejects_interior_nul() {
        use std::os::unix::ffi::OsStrExt;
        let p = Path::new(std::ffi::OsStr::from_bytes(b"/tmp/a\0b"));
        let err = bind_listener(p).expect_err("NUL path must fail");
        assert_eq!(err.kind(), io::ErrorKind::InvalidInput, "{err}");
    }

    struct DropGuard<'a>(&'a PathBuf);
    impl<'a> Drop for DropGuard<'a> {
        fn drop(&mut self) {
            let _ = std::fs::remove_file(self.0);
        }
    }
}
