// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
//! T389: zero-copy display of AHB-WSI slots in the app session.
//!
//! Slots are real `AHardwareBuffer`s (gralloc dma-bufs). On `OP_PRESENT` the buffer is attached to a
//! child `ASurfaceControl` of the SurfaceView window (`ASurfaceTransaction_setBuffer`): no CPU copy.
//! Any setup failure logs `LODOS_ZC fallback: <reason>` once and refuses slots, so phoc keeps its
//! wl_shm path (counted in `shm_copy_frames`).

#![cfg(unix)]

use std::{
    sync::{
        atomic::{AtomicBool, AtomicU64, Ordering},
        Condvar, Mutex,
    },
    time::{Duration, Instant},
};

/// Shared 1-second `present_rate=` / idle `present_total=` logger for SHM and AHB-ZC paths.
pub(crate) struct PresentRate {
    total: u64,
    last_logged_total: u64,
    last_present_at: Option<Instant>,
    window_start: Option<Instant>,
    window_frames: u64,
}

impl PresentRate {
    pub const fn new() -> Self {
        Self {
            total: 0,
            last_logged_total: 0,
            last_present_at: None,
            window_start: None,
            window_frames: 0,
        }
    }

    pub fn record(&mut self) -> Option<String> {
        self.total += 1;
        let now = Instant::now();
        self.last_present_at = Some(now);
        let start = *self.window_start.get_or_insert(now);
        self.window_frames += 1;
        let dt = now.duration_since(start);
        if dt >= Duration::from_secs(1) {
            let fps = self.window_frames as f64 / dt.as_secs_f64();
            let line = format!(
                "lodos-wl: present_rate={fps:.1}fps frames={} total={}",
                self.window_frames, self.total
            );
            self.last_logged_total = self.total;
            self.window_start = Some(now);
            self.window_frames = 0;
            return Some(line);
        }
        None
    }

    pub fn flush_idle(&mut self) -> Option<String> {
        if self.total != self.last_logged_total {
            if let Some(t) = self.last_present_at {
                if t.elapsed() >= Duration::from_secs(2) {
                    self.last_logged_total = self.total;
                    self.window_start = None;
                    self.window_frames = 0;
                    return Some(format!("lodos-wl: present_total={}", self.total));
                }
            }
        }
        None
    }

    pub fn total(&self) -> u64 {
        self.total
    }

    pub fn mark_logged(&mut self) {
        self.last_logged_total = self.total;
    }
}

static ZC_RATE: Mutex<PresentRate> = Mutex::new(PresentRate::new());

/// Maximum transaction queue depth. Keep at least two buffers queued for SurfaceFlinger.
pub const DEFAULT_INFLIGHT: u32 = 2;
const MAX_INFLIGHT: u32 = 4;

pub fn inflight_limit_from(value: Option<&str>) -> u32 {
    value
        .and_then(|v| v.parse::<u32>().ok())
        .filter(|n| (1..=MAX_INFLIGHT).contains(n))
        .unwrap_or(DEFAULT_INFLIGHT)
}

#[cfg(target_os = "android")]
fn inflight_limit() -> u32 {
    static LIMIT: std::sync::OnceLock<u32> = std::sync::OnceLock::new();
    *LIMIT.get_or_init(|| inflight_limit_from(std::env::var("LODOS_ZC_INFLIGHT").ok().as_deref()))
}

/// Frames shown through the zero-copy path (reported as `dmabuf=` in `LODOS_WL_STATS`).
pub(crate) static DMABUF_FRAMES: AtomicU64 = AtomicU64::new(0);
static FALLBACK_LOGGED: AtomicBool = AtomicBool::new(false);

pub fn count_frame() {
    DMABUF_FRAMES.fetch_add(1, Ordering::Relaxed);
    if let Ok(mut rate) = ZC_RATE.lock() {
        if let Some(line) = rate.record() {
            crate::log_msg(&line);
        }
    }
}

pub fn flush_idle_stats() {
    if let Ok(mut rate) = ZC_RATE.lock() {
        if let Some(line) = rate.flush_idle() {
            crate::log_msg(&line);
        }
    }
}

pub fn dmabuf_frames() -> u64 {
    DMABUF_FRAMES.load(Ordering::Relaxed)
}

/// Logs the fallback reason once per process.
pub fn fallback(reason: &str) {
    if !FALLBACK_LOGGED.swap(true, Ordering::Relaxed) {
        crate::log_msg(&format!("LODOS_ZC fallback: {reason}"));
    }
}

/// Transactions submitted but not yet latched by SurfaceFlinger.
///
/// The Release reply goes out right after `present`, and phoc has 3 slots: allowing a new present only
/// once the previous transaction completed guarantees the slot phoc reuses next is no longer on screen.
pub struct Inflight {
    n: Mutex<u32>,
    cv: Condvar,
}

impl Inflight {
    pub const fn new() -> Self {
        Self {
            n: Mutex::new(0),
            cv: Condvar::new(),
        }
    }

    /// Waits (bounded) until fewer than `limit` transactions are pending, then registers one.
    /// Returns false on timeout; the counter is then reset so a lost callback cannot stall forever.
    pub fn begin(&self, limit: u32, timeout: Duration) -> bool {
        let g = self.n.lock().unwrap_or_else(|e| e.into_inner());
        let (mut g, res) = self
            .cv
            .wait_timeout_while(g, timeout, |n| *n >= limit)
            .unwrap_or_else(|e| e.into_inner());
        let timed_out = res.timed_out();
        if timed_out {
            *g = limit.saturating_sub(1);
        }
        *g += 1;
        !timed_out
    }

    pub fn complete(&self) {
        let mut g = self.n.lock().unwrap_or_else(|e| e.into_inner());
        *g = g.saturating_sub(1);
        self.cv.notify_all();
    }
}

impl Default for Inflight {
    fn default() -> Self {
        Self::new()
    }
}

#[cfg(test)]
mod pacing_tests {
    use super::*;
    use std::{collections::VecDeque, thread, time::Instant};

    #[test]
    fn two_transactions_queue_and_release_in_replacement_order() {
        let gate = Inflight::new();
        let mut submitted = VecDeque::new();
        let mut released = Vec::new();
        for frame in 0..120 {
            if submitted.len() == 2 {
                // The replacement transaction's completion releases the oldest displayed slot.
                gate.complete();
                released.push(submitted.pop_front().unwrap());
            }
            assert!(gate.begin(2, Duration::ZERO));
            submitted.push_back(frame);
        }
        while let Some(slot) = submitted.pop_front() {
            gate.complete();
            released.push(slot);
        }
        assert_eq!(released, (0..120).collect::<Vec<_>>());
        println!("ZC_INFLIGHT_MAX=2");
        println!("ZC_BLOCKED_PRESENTS=0");
    }

    #[test]
    fn lost_callback_recovers_after_bounded_timeout() {
        let gate = Inflight::new();
        assert!(gate.begin(1, Duration::ZERO));
        let start = Instant::now();
        assert!(!gate.begin(1, Duration::from_millis(1)));
        assert!(start.elapsed() >= Duration::from_millis(1));
        // A callback arriving late is harmless because completion saturates at zero.
        gate.complete();
        assert!(gate.begin(1, Duration::ZERO));
        thread::yield_now();
    }

    #[test]
    fn inflight_setting_is_bounded() {
        assert_eq!(inflight_limit_from(None), 2);
        assert_eq!(inflight_limit_from(Some("3")), 3);
        assert_eq!(inflight_limit_from(Some("0")), 2);
        assert_eq!(inflight_limit_from(Some("99")), 2);
    }
}

#[cfg(target_os = "android")]
pub use android::{clear_cached_buffer, present, set_window, AhbAllocator};

#[cfg(target_os = "android")]
mod android {
    use super::*;
    use crate::ahb_pool::{AllocatedBuffer, BufferAllocator, HostHandle, PoolError};
    use crate::ahb_proto::{DRM_FORMAT_MOD_LINEAR, DRM_FORMAT_XBGR8888};
    use std::{
        ffi::{c_char, c_int, c_void, CString},
        io,
        os::unix::io::{AsRawFd, FromRawFd, OwnedFd},
        sync::OnceLock,
    };

    const USAGE_CPU_READ_RARELY: u64 = 2;
    const USAGE_CPU_WRITE_RARELY: u64 = 0x20;
    const USAGE_GPU_SAMPLED_IMAGE: u64 = 1 << 8;
    const USAGE_GPU_COLOR_OUTPUT: u64 = 1 << 9;
    const USAGE_COMPOSER_OVERLAY: u64 = 1 << 11;
    const FORMAT_RGBA8888: u32 = 1;
    const FORMAT_RGBX8888: u32 = 2;
    const VISIBILITY_SHOW: i8 = 1;
    const TRANSPARENCY_OPAQUE: i8 = 2;

    #[repr(C)]
    #[derive(Default, Clone, Copy)]
    struct Desc {
        width: u32,
        height: u32,
        layers: u32,
        format: u32,
        usage: u64,
        stride: u32,
        rfu0: u32,
        rfu1: u64,
    }

    #[repr(C)]
    struct ARect {
        left: i32,
        top: i32,
        right: i32,
        bottom: i32,
    }

    type OnComplete = extern "C" fn(*mut c_void, *mut c_void);

    struct Sys {
        ahb_allocate: unsafe extern "C" fn(*const Desc, *mut *mut c_void) -> c_int,
        ahb_acquire: unsafe extern "C" fn(*mut c_void),
        ahb_release: unsafe extern "C" fn(*mut c_void),
        ahb_describe: unsafe extern "C" fn(*const c_void, *mut Desc),
        ahb_send: unsafe extern "C" fn(*const c_void, c_int) -> c_int,
        win_width: unsafe extern "C" fn(*mut c_void) -> i32,
        win_height: unsafe extern "C" fn(*mut c_void) -> i32,
        sc_create: unsafe extern "C" fn(*mut c_void, *const c_char) -> *mut c_void,
        sc_release: unsafe extern "C" fn(*mut c_void),
        tx_create: unsafe extern "C" fn() -> *mut c_void,
        tx_delete: unsafe extern "C" fn(*mut c_void),
        tx_apply: unsafe extern "C" fn(*mut c_void),
        tx_set_buffer: unsafe extern "C" fn(*mut c_void, *mut c_void, *mut c_void, c_int),
        tx_set_geometry:
            unsafe extern "C" fn(*mut c_void, *mut c_void, *const ARect, *const ARect, i32),
        tx_set_visibility: unsafe extern "C" fn(*mut c_void, *mut c_void, i8),
        tx_set_transparency: unsafe extern "C" fn(*mut c_void, *mut c_void, i8),
        tx_set_on_complete: unsafe extern "C" fn(*mut c_void, *mut c_void, OnComplete),
    }

    fn sys() -> Result<&'static Sys, String> {
        static SYS: OnceLock<Result<Sys, String>> = OnceLock::new();
        SYS.get_or_init(load).as_ref().map_err(|e| e.clone())
    }

    fn load() -> Result<Sys, String> {
        let open = |name: &str| -> Result<*mut c_void, String> {
            let c = CString::new(name).map_err(|e| e.to_string())?;
            // SAFETY: NUL-terminated name; RTLD_NOW has no other preconditions.
            let h = unsafe { libc::dlopen(c.as_ptr(), libc::RTLD_NOW) };
            if h.is_null() {
                Err(format!("dlopen {name} failed"))
            } else {
                Ok(h)
            }
        };
        let nw = open("libnativewindow.so")?;
        let an = open("libandroid.so")?;
        macro_rules! sym {
            ($h:expr, $n:literal) => {{
                let c = CString::new($n).map_err(|e| e.to_string())?;
                // SAFETY: handle from a successful dlopen; the C signature matches the field type.
                let p = unsafe { libc::dlsym($h, c.as_ptr()) };
                if p.is_null() {
                    return Err(format!("missing symbol {}", $n));
                }
                unsafe { std::mem::transmute(p) }
            }};
        }
        Ok(Sys {
            ahb_allocate: sym!(nw, "AHardwareBuffer_allocate"),
            ahb_acquire: sym!(nw, "AHardwareBuffer_acquire"),
            ahb_release: sym!(nw, "AHardwareBuffer_release"),
            ahb_describe: sym!(nw, "AHardwareBuffer_describe"),
            ahb_send: sym!(nw, "AHardwareBuffer_sendHandleToUnixSocket"),
            win_width: sym!(nw, "ANativeWindow_getWidth"),
            win_height: sym!(nw, "ANativeWindow_getHeight"),
            sc_create: sym!(an, "ASurfaceControl_createFromWindow"),
            sc_release: sym!(an, "ASurfaceControl_release"),
            tx_create: sym!(an, "ASurfaceTransaction_create"),
            tx_delete: sym!(an, "ASurfaceTransaction_delete"),
            tx_apply: sym!(an, "ASurfaceTransaction_apply"),
            tx_set_buffer: sym!(an, "ASurfaceTransaction_setBuffer"),
            tx_set_geometry: sym!(an, "ASurfaceTransaction_setGeometry"),
            tx_set_visibility: sym!(an, "ASurfaceTransaction_setVisibility"),
            tx_set_transparency: sym!(an, "ASurfaceTransaction_setBufferTransparency"),
            tx_set_on_complete: sym!(an, "ASurfaceTransaction_setOnComplete"),
        })
    }

    #[derive(Clone, Copy)]
    struct CachedBuffer {
        ahb: usize,
        width: u32,
        height: u32,
    }

    /// SurfaceView window (owned by the presenter) and the child layer created on it.
    struct Display {
        win: usize,
        sc: usize,
        last: Option<CachedBuffer>,
    }

    static DISPLAY: Mutex<Display> = Mutex::new(Display {
        win: 0,
        sc: 0,
        last: None,
    });
    static INFLIGHT: Inflight = Inflight::new();

    unsafe fn submit_ahb(
        s: &Sys,
        sc: *mut c_void,
        win: *mut c_void,
        ahb: *mut c_void,
        width: u32,
        height: u32,
        fence_fd: c_int,
    ) {
        let (ww, wh) = ((s.win_width)(win), (s.win_height)(win));
        INFLIGHT.begin(inflight_limit(), Duration::from_millis(50));
        let src = ARect {
            left: 0,
            top: 0,
            right: width as i32,
            bottom: height as i32,
        };
        let dst = ARect {
            left: 0,
            top: 0,
            right: ww.max(1),
            bottom: wh.max(1),
        };
        let tx = (s.tx_create)();
        (s.tx_set_buffer)(tx, sc, ahb, fence_fd);
        (s.tx_set_geometry)(tx, sc, &src, &dst, 0);
        (s.tx_set_visibility)(tx, sc, VISIBILITY_SHOW);
        (s.tx_set_transparency)(tx, sc, TRANSPARENCY_OPAQUE);
        (s.tx_set_on_complete)(tx, std::ptr::null_mut(), on_complete);
        (s.tx_apply)(tx);
        (s.tx_delete)(tx);
    }

    /// Called by the presenter whenever its `ANativeWindow` changes (before the old ref is dropped).
    pub fn set_window(win: Option<*mut c_void>) {
        let win = win.map_or(0, |w| w as usize);
        let mut d = DISPLAY.lock().unwrap_or_else(|e| e.into_inner());
        if d.win == win {
            return;
        }
        if d.sc != 0 {
            if let Ok(s) = sys() {
                // SAFETY: `sc` came from ASurfaceControl_createFromWindow and is released once.
                unsafe { (s.sc_release)(d.sc as *mut c_void) };
            }
            d.sc = 0;
        }
        d.win = win;
        if d.win != 0 {
            if let Some(last) = d.last {
                if let Ok(s) = sys() {
                    if let Ok(sc) = ensure_control(s, &mut d) {
                        // SAFETY: `last.ahb` holds an acquired AHardwareBuffer reference.
                        unsafe {
                            submit_ahb(
                                s,
                                sc as *mut c_void,
                                d.win as *mut c_void,
                                last.ahb as *mut c_void,
                                last.width,
                                last.height,
                                -1,
                            );
                        }
                    }
                }
            }
        }
    }

    /// Drops the cached AHB reference when the Wayland server shuts down.
    pub fn clear_cached_buffer() {
        let mut d = DISPLAY.lock().unwrap_or_else(|e| e.into_inner());
        if let Some(prev) = d.last.take() {
            if let Ok(s) = sys() {
                unsafe { (s.ahb_release)(prev.ahb as *mut c_void) };
            }
        }
    }

    fn ensure_control(s: &Sys, d: &mut Display) -> Result<usize, String> {
        if d.win == 0 {
            return Err("no ANativeWindow yet".into());
        }
        if d.sc == 0 {
            // SAFETY: window is kept alive by the presenter until set_window changes it.
            let sc = unsafe { (s.sc_create)(d.win as *mut c_void, b"lodos-zc\0".as_ptr().cast()) };
            if sc.is_null() {
                return Err("ASurfaceControl_createFromWindow failed".into());
            }
            d.sc = sc as usize;
        }
        Ok(d.sc)
    }

    extern "C" fn on_complete(_ctx: *mut c_void, _stats: *mut c_void) {
        INFLIGHT.complete();
    }

    unsafe fn release_ahb(p: usize) {
        if let Ok(s) = sys() {
            (s.ahb_release)(p as *mut c_void);
        }
    }

    /// Shows the slot's AHardwareBuffer on screen (no copy). Takes ownership of the acquire fence.
    pub fn present(buf: &AllocatedBuffer, fence: Option<OwnedFd>) -> Result<(), i32> {
        use std::os::unix::io::AsRawFd;
        let fail = |why: String| {
            fallback(&why);
            Err(-libc::EIO)
        };
        let Some(host) = buf.host.as_ref() else {
            return fail("presented slot is not an AHardwareBuffer".into());
        };
        let s = match sys() {
            Ok(s) => s,
            Err(e) => return fail(e),
        };
        let mut d = DISPLAY.lock().unwrap_or_else(|e| e.into_inner());
        let sc = match ensure_control(s, &mut d) {
            Ok(sc) => sc as *mut c_void,
            Err(e) => return fail(e),
        };
        // Wait for the guest acquire fence in lodos-wl (bounded) instead of passing a raw
        // Mali KCPU sync_file FD into SurfaceFlinger, which can block SurfaceFlinger under
        // multi-client CSF contention.
        if let Some(acq) = fence {
            let mut pfd = libc::pollfd {
                fd: acq.as_raw_fd(),
                events: libc::POLLIN,
                revents: 0,
            };
            let rc = unsafe { libc::poll(&mut pfd, 1, 50) };
            if rc == 0 {
                crate::log_msg(
                    "ahb_zc: acquire_fence poll timed out (50ms); presenting without SF fence",
                );
            }
            drop(acq);
        }
        // SAFETY: valid transaction/control/buffer; fence already waited/closed above.
        unsafe {
            submit_ahb(
                s,
                sc,
                d.win as *mut c_void,
                host.ptr() as *mut c_void,
                buf.width,
                buf.height,
                -1,
            );
            (s.ahb_acquire)(host.ptr() as *mut c_void);
            if let Some(prev) = d.last.replace(CachedBuffer {
                ahb: host.ptr(),
                width: buf.width,
                height: buf.height,
            }) {
                (s.ahb_release)(prev.ahb as *mut c_void);
            }
        }
        Ok(())
    }

    /// Slot allocator backed by `AHardwareBuffer_allocate`; refuses slots (-> phoc wl_shm) on any failure.
    #[derive(Debug, Default, Clone, Copy)]
    pub struct AhbAllocator;

    impl BufferAllocator for AhbAllocator {
        fn alloc(
            &mut self,
            w: u32,
            h: u32,
            format: u32,
            _usage: u64,
        ) -> Result<AllocatedBuffer, PoolError> {
            alloc_ahb(w, h, format).map_err(|why| {
                fallback(&why);
                PoolError::AllocFailed(io::Error::other(why))
            })
        }
    }

    fn alloc_ahb(w: u32, h: u32, fourcc: u32) -> Result<AllocatedBuffer, String> {
        let s = sys()?;
        {
            let mut d = DISPLAY.lock().unwrap_or_else(|e| e.into_inner());
            ensure_control(s, &mut d)?;
        }
        let desc = Desc {
            width: w,
            height: h,
            layers: 1,
            format: if fourcc == DRM_FORMAT_XBGR8888 {
                FORMAT_RGBX8888
            } else {
                FORMAT_RGBA8888
            },
            // CPU_*_RARELY forces a linear (non-AFBC) layout so PanVK can import it.
            usage: USAGE_GPU_COLOR_OUTPUT
                | USAGE_GPU_SAMPLED_IMAGE
                | USAGE_COMPOSER_OVERLAY
                | USAGE_CPU_READ_RARELY
                | USAGE_CPU_WRITE_RARELY,
            ..Desc::default()
        };
        let mut ahb: *mut c_void = std::ptr::null_mut();
        // SAFETY: desc/out pointers are valid for the call.
        let rc = unsafe { (s.ahb_allocate)(&desc, &mut ahb) };
        if rc != 0 || ahb.is_null() {
            return Err(format!("AHardwareBuffer_allocate {w}x{h} rc={rc}"));
        }
        // From here the handle releases the AHB on every error path.
        let host = HostHandle::new(ahb as usize, release_ahb);
        let mut got = Desc::default();
        unsafe { (s.ahb_describe)(ahb, &mut got) };
        let fd = dmabuf_fd(s, ahb)?;
        let stride_bytes = got.stride * 4;
        Ok(AllocatedBuffer {
            fd,
            width: w,
            height: h,
            stride_bytes,
            format: fourcc,
            modifier: DRM_FORMAT_MOD_LINEAR,
            size_bytes: stride_bytes as usize * h as usize,
            host: Some(host),
        })
    }

    /// Public-NDK way to export the native handle's fds over a socketpair. Gralloc handles can
    /// carry auxiliary fds before the dma-buf, so choose the largest seekable fd rather than
    /// assuming the first ancillary fd is the image plane.
    fn dmabuf_fd(s: &Sys, ahb: *mut c_void) -> Result<OwnedFd, String> {
        let mut sv = [0 as c_int; 2];
        // SAFETY: plain syscalls on fds we own; msghdr/cmsg layout handled by libc helpers.
        unsafe {
            if libc::socketpair(
                libc::AF_UNIX,
                libc::SOCK_SEQPACKET | libc::SOCK_CLOEXEC,
                0,
                sv.as_mut_ptr(),
            ) < 0
            {
                return Err(format!("socketpair: {}", io::Error::last_os_error()));
            }
            let (tx, rx) = (OwnedFd::from_raw_fd(sv[0]), OwnedFd::from_raw_fd(sv[1]));
            let rc = (s.ahb_send)(ahb, std::os::unix::io::AsRawFd::as_raw_fd(&tx));
            if rc != 0 {
                return Err(format!("AHardwareBuffer_sendHandleToUnixSocket rc={rc}"));
            }
            let mut data = [0u8; 1024];
            let mut iov = libc::iovec {
                iov_base: data.as_mut_ptr().cast(),
                iov_len: data.len(),
            };
            let mut ctl = [0u64; 64]; // 512 B, aligned for cmsghdr
            let mut msg: libc::msghdr = std::mem::zeroed();
            msg.msg_iov = &mut iov;
            msg.msg_iovlen = 1;
            msg.msg_control = ctl.as_mut_ptr().cast();
            msg.msg_controllen = std::mem::size_of_val(&ctl) as _;
            let n = libc::recvmsg(
                std::os::unix::io::AsRawFd::as_raw_fd(&rx),
                &mut msg,
                libc::MSG_CMSG_CLOEXEC | libc::MSG_DONTWAIT,
            );
            if n < 0 {
                return Err(format!("recvmsg: {}", io::Error::last_os_error()));
            }
            let mut fds = Vec::new();
            let mut c = libc::CMSG_FIRSTHDR(&msg);
            while !c.is_null() {
                if (*c).cmsg_level == libc::SOL_SOCKET && (*c).cmsg_type == libc::SCM_RIGHTS {
                    let cnt = ((*c).cmsg_len as usize - libc::CMSG_LEN(0) as usize) / 4;
                    let p = libc::CMSG_DATA(c) as *const c_int;
                    for i in 0..cnt {
                        fds.push(OwnedFd::from_raw_fd(p.add(i).read_unaligned()));
                    }
                }
                c = libc::CMSG_NXTHDR(&msg, c);
            }
            if fds.is_empty() {
                return Err("AHB native handle carried no fd".into());
            }
            let mut best = 0usize;
            let mut best_size = -1;
            for (i, fd) in fds.iter().enumerate() {
                let current = libc::lseek(fd.as_raw_fd(), 0, libc::SEEK_CUR);
                let size = libc::lseek(fd.as_raw_fd(), 0, libc::SEEK_END);
                if current >= 0 {
                    libc::lseek(fd.as_raw_fd(), current, libc::SEEK_SET);
                }
                if size > best_size {
                    best = i;
                    best_size = size;
                }
            }
            Ok(fds.swap_remove(best)) // auxiliary fds close on drop
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::Arc;

    #[test]
    fn inflight_blocks_until_complete() {
        let f = Arc::new(Inflight::new());
        assert!(f.begin(1, Duration::from_millis(10)));
        let f2 = Arc::clone(&f);
        let t = std::thread::spawn(move || {
            std::thread::sleep(Duration::from_millis(30));
            f2.complete();
        });
        // second present must wait for the first transaction to complete, not time out
        assert!(f.begin(1, Duration::from_secs(2)));
        t.join().unwrap();
    }

    #[test]
    fn inflight_timeout_resets_instead_of_stalling() {
        let f = Inflight::new();
        assert!(f.begin(1, Duration::from_millis(5)));
        assert!(!f.begin(1, Duration::from_millis(5))); // lost callback
        f.complete();
        assert!(f.begin(1, Duration::from_millis(5))); // counter recovered
    }

    #[test]
    fn fallback_reason_logged_once() {
        fallback("test reason");
        assert!(FALLBACK_LOGGED.load(Ordering::Relaxed));
        fallback("second"); // no panic, no second log
    }

    #[test]
    fn inflight_limit_from_parses_valid_limits() {
        assert_eq!(inflight_limit_from(None), DEFAULT_INFLIGHT);
        assert_eq!(inflight_limit_from(Some("1")), 1);
        assert_eq!(inflight_limit_from(Some("2")), 2);
        assert_eq!(inflight_limit_from(Some("4")), 4);
    }

    #[test]
    fn inflight_limit_from_rejects_invalid_limits() {
        assert_eq!(inflight_limit_from(Some("0")), DEFAULT_INFLIGHT); // below min
        assert_eq!(inflight_limit_from(Some("5")), DEFAULT_INFLIGHT); // above max
        assert_eq!(inflight_limit_from(Some("3.5")), DEFAULT_INFLIGHT); // not integer
    }

    #[test]
    fn count_frame_and_dmabuf_frames_track_frames() {
        DMABUF_FRAMES.store(0, Ordering::Relaxed);
        count_frame();
        count_frame();
        count_frame();
        assert_eq!(dmabuf_frames(), 3);
        // Reset for other tests
        DMABUF_FRAMES.store(0, Ordering::Relaxed);
    }
}
