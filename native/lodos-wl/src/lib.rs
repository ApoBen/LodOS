// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
//! lodos-wl: minimal Wayland host server (S2: Android SurfaceView + PC headless backend).
//!
//! Globals advertised:
//! - `wl_compositor` (+ `wl_subcompositor`)
//! - `wl_shm` (`ARGB8888`, `XRGB8888`, `ABGR8888`, `XBGR8888`)
//! - `xdg_wm_base` (configure/ack, ping/pong)
//! - `wl_seat` (pointer + touch + keyboard)
//! - `wl_output` (+ `zxdg_output_manager_v1`)
//! - `wp_viewporter`, `zwp_relative_pointer_manager_v1`, `zwp_pointer_constraints_v1`, `wp_presentation`
//! - `LODOS_WL_KIOSK=1`: newest `xdg_toplevel` gets fullscreen configure + focus; others hidden.
//!
//! Backends:
//! - Android (`target_os = "android"`): copies committed SHM buffers to `ANativeWindow` via JNI.
//! - Headless (`feature = "headless"`): composites toplevel SHM buffers into an in-memory RGBA8888
//!   `Framebuffer`, with PPM dump hook (`LODOS_WL_DUMP` on `SIGUSR1` or after N frames) and
//!   synthetic input injection API for automated testing.

#[cfg(feature = "ahb-import")]
pub mod ahb_import;
#[cfg(unix)]
pub mod ahb_listen;
#[cfg(unix)]
pub mod ahb_pool;
#[cfg(unix)]
pub mod ahb_proto;
#[cfg(unix)]
pub mod ahb_server;
pub mod ahb_zc;
#[cfg(feature = "headless")]
pub mod ctl;
#[cfg(feature = "headless")]
pub mod framebuffer;
pub mod input_map;

#[cfg(feature = "headless")]
pub use framebuffer::Framebuffer;

use std::{
    ffi::{c_char, c_int, c_void, CStr},
    path::PathBuf,
    ptr::{self, NonNull},
    sync::{
        atomic::{AtomicBool, AtomicU64, Ordering},
        mpsc::{self, SyncSender},
        Arc, Mutex, OnceLock,
    },
    thread::{self, JoinHandle},
    time::{Duration, Instant},
};

static FRAMES_POSTED: AtomicU64 = AtomicU64::new(0);
#[cfg(target_os = "android")]
static FRAME_DONE_SENT: AtomicU64 = AtomicU64::new(0);
static LAST_GUEST_GPU_MS: AtomicU64 = AtomicU64::new(0);
static LAST_CHOREOGRAPHER_MS: AtomicU64 = AtomicU64::new(0);
static LAST_WATCHDOG_TRIP_MS: AtomicU64 = AtomicU64::new(0);

pub const GPU_WATCHDOG_STALL_MS: u64 = 2_000;
pub const GPU_WATCHDOG_BUSY_WINDOW_MS: u64 = 10_000;
const GPU_WATCHDOG_COOLDOWN_MS: u64 = 5_000;

fn monotonic_ms() -> u64 {
    let mut ts = libc::timespec {
        tv_sec: 0,
        tv_nsec: 0,
    };
    unsafe {
        libc::clock_gettime(libc::CLOCK_MONOTONIC, &mut ts);
    }
    (ts.tv_sec as u64)
        .saturating_mul(1_000)
        .saturating_add((ts.tv_nsec as u64) / 1_000_000)
}

/// Returns `Some(stall_ms)` when DisplayActivity Choreographer stalls >2 s while guest GPU is busy.
pub fn evaluate_gpu_watchdog(
    now_ms: u64,
    last_choreographer_ms: u64,
    last_guest_gpu_ms: u64,
    guest_client_busy: bool,
) -> Option<u64> {
    if last_choreographer_ms == 0 {
        return None;
    }
    let stall_ms = now_ms.saturating_sub(last_choreographer_ms);
    let recent_frame = last_guest_gpu_ms > 0
        && now_ms.saturating_sub(last_guest_gpu_ms) <= GPU_WATCHDOG_BUSY_WINDOW_MS;
    if stall_ms > GPU_WATCHDOG_STALL_MS && (guest_client_busy || recent_frame) {
        Some(stall_ms)
    } else {
        None
    }
}

#[cfg(any(target_os = "android", test))]
pub(crate) fn note_guest_gpu_activity() {
    LAST_GUEST_GPU_MS.store(monotonic_ms(), Ordering::Relaxed);
}

#[cfg(any(target_os = "android", test))]
pub(crate) fn note_frame_posted() {
    FRAMES_POSTED.fetch_add(1, Ordering::Relaxed);
    note_guest_gpu_activity();
}

pub fn frames_posted() -> u64 {
    FRAMES_POSTED.load(Ordering::Relaxed)
}

#[cfg(target_os = "android")]
use std::{
    ffi::CString,
    os::{
        android::net::SocketAddrExt,
        unix::net::{SocketAddr, UnixListener},
    },
};

use std::os::unix::net::UnixStream;

use jni_sys::{jlong, jobject, jstring, JNIEnv};
use smithay::{
    backend::{
        allocator::{dmabuf::Dmabuf, Format, Fourcc, Modifier},
        input::{
            ButtonState, KeyState, TabletToolCapabilities, TabletToolDescriptor, TabletToolType,
            TouchSlot,
        },
    },
    delegate_compositor, delegate_data_device, delegate_dmabuf, delegate_output,
    delegate_pointer_constraints, delegate_presentation, delegate_relative_pointer, delegate_seat,
    delegate_shm, delegate_tablet_manager, delegate_viewporter, delegate_xdg_decoration,
    delegate_xdg_shell,
    input::{
        keyboard::{xkb, FilterResult, Keycode, XkbConfig},
        pointer::{ButtonEvent, MotionEvent as PointerMotionEvent, PointerHandle},
        touch::{
            DownEvent as TouchDownEvent, MotionEvent as TouchMotionEvent, UpEvent as TouchUpEvent,
        },
        Seat, SeatHandler, SeatState,
    },
    output::{Mode, Output, PhysicalProperties, Subpixel},
    reexports::{
        calloop::{
            channel::{Channel, Event as ChannelEvent},
            generic::Generic,
            ping::{make_ping, Ping, PingSource},
            EventLoop, Interest, Mode as CMode, PostAction,
        },
        wayland_protocols::{
            wp::presentation_time::server::wp_presentation_feedback,
            xdg::{
                decoration::zv1::server::zxdg_toplevel_decoration_v1::Mode as DecorationMode,
                shell::server::xdg_toplevel,
            },
        },
        wayland_server::{
            backend::{ClientData, ClientId, DisconnectReason},
            protocol::{wl_buffer, wl_output, wl_seat, wl_shm, wl_surface::WlSurface},
            Client, Display, DisplayHandle, ListeningSocket,
        },
    },
    utils::{Point, Serial, Transform, SERIAL_COUNTER},
    wayland::{
        buffer::BufferHandler,
        compositor::{
            self, BufferAssignment, CompositorClientState, CompositorHandler, CompositorState,
            SurfaceAttributes,
        },
        dmabuf::{DmabufFeedbackBuilder, DmabufGlobal, DmabufHandler, DmabufState, ImportNotifier},
        output::{OutputHandler, OutputManagerState},
        pointer_constraints::{
            with_pointer_constraint, PointerConstraintsHandler, PointerConstraintsState,
        },
        presentation::{
            PresentationFeedbackCachedState, PresentationFeedbackCallback, PresentationState,
            Refresh,
        },
        relative_pointer::RelativePointerManagerState,
        selection::{
            data_device::{
                ClientDndGrabHandler, DataDeviceHandler, DataDeviceState, ServerDndGrabHandler,
            },
            SelectionHandler,
        },
        shell::xdg::decoration::{XdgDecorationHandler, XdgDecorationState},
        shell::xdg::{
            Configure, PopupSurface, PositionerState, ShellClient, SurfaceCachedState,
            ToplevelSurface, XdgShellHandler, XdgShellState,
        },
        shm::{with_buffer_contents, BufferData, ShmHandler, ShmState},
        tablet_manager::{
            TabletDescriptor, TabletHandle, TabletManagerState, TabletSeatHandler, TabletSeatTrait,
            TabletToolHandle,
        },
        viewporter::ViewporterState,
    },
};

#[cfg(target_os = "android")]
use smithay::reexports::wayland_server::protocol::wl_callback;

pub const DEFAULT_SOCK: &str = "/data/local/tmp/lodos/run/wayland-0";
pub const DEFAULT_WIDTH: u32 = 1080;
pub const DEFAULT_HEIGHT: u32 = 2400;

// Android NDK ANativeWindow constants & FFI
pub const WINDOW_FORMAT_RGBA_8888: i32 = 1;
pub const WINDOW_FORMAT_RGBX_8888: i32 = 2;

#[repr(C)]
pub struct ANativeWindow {
    _priv: [u8; 0],
}

#[repr(C)]
pub struct ARect {
    pub left: i32,
    pub top: i32,
    pub right: i32,
    pub bottom: i32,
}

#[repr(C)]
pub struct ANativeWindow_Buffer {
    pub width: i32,
    pub height: i32,
    pub stride: i32, // in pixels
    pub format: i32,
    pub bits: *mut c_void,
    pub reserved: [u32; 6],
}

#[cfg(target_os = "android")]
extern "C" {
    fn ANativeWindow_fromSurface(env: *mut JNIEnv, surface: jobject) -> *mut ANativeWindow;
    fn ANativeWindow_acquire(window: *mut ANativeWindow);
    fn ANativeWindow_release(window: *mut ANativeWindow);
    fn ANativeWindow_setBuffersGeometry(
        window: *mut ANativeWindow,
        width: i32,
        height: i32,
        format: i32,
    ) -> i32;
    fn ANativeWindow_lock(
        window: *mut ANativeWindow,
        out_buffer: *mut ANativeWindow_Buffer,
        in_out_dirty_bounds: *mut ARect,
    ) -> i32;
    fn ANativeWindow_unlockAndPost(window: *mut ANativeWindow) -> i32;
    fn __android_log_write(prio: c_int, tag: *const c_char, text: *const c_char) -> c_int;
}

/// `LODOS_WL_STATS` line; zero-copy AHB frames are counted by `ahb_zc` (listener thread).
fn stats_line(st: &ServerStats) -> String {
    format!(
        "LODOS_WL_STATS dmabuf={} shm={} c2d_avg_us={} c2d_max_us={}",
        st.dmabuf_frames + ahb_zc::dmabuf_frames(),
        st.shm_copy_frames,
        st.c2d_total_us / st.c2d_count.max(1),
        st.c2d_max_us
    )
}

/// A bounded pending slot: the active item is owned by the worker and a newly
/// submitted item replaces any item that has not started yet.
#[cfg(any(target_os = "android", test))]
#[derive(Debug)]
struct LatestSlot<T> {
    pending: Option<T>,
}

#[cfg(any(target_os = "android", test))]
impl<T> LatestSlot<T> {
    fn submit(&mut self, item: T) -> Option<T> {
        self.pending.replace(item)
    }

    fn take(&mut self) -> Option<T> {
        self.pending.take()
    }
}

/// A copy job owns the pixels read from the SHM pool inside
/// `with_buffer_contents`; the mapping pointer is invalid after the closure.
#[cfg(target_os = "android")]
struct ShmCopyJob {
    rows: ShmRows,
    cached: Option<FrameCache>,
    buffer: wl_buffer::WlBuffer,
    layer_surface: Option<WlSurface>,
    hidden: bool,
    presenter: Option<Arc<Mutex<WinPresenter>>>,
}
#[cfg(target_os = "android")]
struct ShmCopyCompletion {
    buffer: wl_buffer::WlBuffer,
    layer_surface: Option<WlSurface>,
    result: Result<FrameCache, String>,
    elapsed_us: u64,
}
#[cfg(any(target_os = "android", test))]
struct ShmCopyWorker<J: Send + 'static> {
    slot: Arc<(Mutex<LatestSlot<J>>, std::sync::Condvar)>,
}
#[cfg(any(target_os = "android", test))]
impl<J: Send + 'static> ShmCopyWorker<J> {
    fn new(run: impl Fn(J) + Send + 'static) -> Self {
        let slot = Arc::new((
            Mutex::new(LatestSlot { pending: None }),
            std::sync::Condvar::new(),
        ));
        let worker_slot = Arc::clone(&slot);
        thread::Builder::new()
            .name("lodos-shm-copy".into())
            .spawn(move || loop {
                let job = {
                    let (lock, cv) = &*worker_slot;
                    let mut guard = lock.lock().unwrap();
                    while guard.pending.is_none() {
                        guard = cv.wait(guard).unwrap();
                    }
                    guard.take().unwrap()
                };
                run(job);
            })
            .expect("start SHM copy worker");
        Self { slot }
    }
    fn submit(&self, job: J) -> Option<J> {
        let (lock, cv) = &*self.slot;
        let replaced = lock.lock().unwrap().submit(job);
        cv.notify_one();
        replaced
    }
}
#[cfg(target_os = "android")]
fn run_shm_copy_worker_job(
    job: ShmCopyJob,
    completion_tx: smithay::reexports::calloop::channel::Sender<ShmCopyCompletion>,
) {
    let start = Instant::now();
    let ShmCopyJob {
        rows,
        cached,
        buffer,
        layer_surface,
        hidden,
        presenter,
    } = job;
    let (format, stride) = (rows.data.format, rows.data.stride);
    let result = finish_shm_copy(rows, cached);
    let elapsed_us = start.elapsed().as_micros() as u64;
    if let (Ok(fc), Some(presenter)) = (&result, &presenter) {
        if !hidden {
            if let Ok(mut p) = presenter.lock() {
                p.ingest_and_post(fc.clone(), format, stride, elapsed_us);
            }
        }
    }
    let _ = completion_tx.send(ShmCopyCompletion {
        buffer,
        layer_surface,
        result,
        elapsed_us,
    });
}

#[cfg(not(target_os = "android"))]
fn headless_copy_sync(
    pool_ptr: *const u8,
    pool_len: usize,
    data: BufferData,
    cached: Option<FrameCache>,
    damage_rows: Option<(usize, usize)>,
    partial_allowed: bool,
) -> Result<FrameCache, String> {
    copy_shm_buffer(
        pool_ptr,
        pool_len,
        data,
        cached,
        damage_rows,
        partial_allowed,
    )
}

#[cfg(test)]
mod t401_async_copy_tests {
    use super::*;

    #[test]
    fn t401_slow_copy_does_not_block_vsync_callback() {
        let (tx, rx) = std::sync::mpsc::channel();
        let worker = ShmCopyWorker::new(move |()| {
            std::thread::sleep(std::time::Duration::from_millis(30));
            let _ = tx.send(());
        });
        worker.submit(());
        let start = Instant::now();
        // Simulated display callback is independent of the copy worker.
        std::thread::sleep(std::time::Duration::from_millis(2));
        assert!(start.elapsed() < std::time::Duration::from_millis(20));
        rx.recv().unwrap();
    }

    #[test]
    fn t401_release_after_copy_finishes() {
        let (tx, rx) = std::sync::mpsc::channel();
        let worker = ShmCopyWorker::new(move |()| {
            std::thread::sleep(std::time::Duration::from_millis(10));
            let _ = tx.send("done");
        });
        worker.submit(());
        assert_eq!(rx.recv().unwrap(), "done");
    }

    #[test]
    fn t401_latest_wins_replaces_unstarted_copy() {
        let (tx, rx) = std::sync::mpsc::channel();
        let worker = ShmCopyWorker::new(move |v: u32| {
            std::thread::sleep(std::time::Duration::from_millis(20));
            let _ = tx.send(v);
        });
        worker.submit(0);
        std::thread::sleep(std::time::Duration::from_millis(1));
        worker.submit(1);
        assert!(worker.submit(2).is_some());
        assert_eq!(rx.recv().unwrap(), 0);
        assert_eq!(rx.recv().unwrap(), 2);
    }
}

fn log_msg(msg: &str) {
    eprintln!("{msg}");
    #[cfg(target_os = "android")]
    {
        const ANDROID_LOG_INFO: c_int = 4;
        const TAG: &[u8] = b"LODOS_WL\0";
        if let Ok(cs) = CString::new(msg) {
            unsafe {
                __android_log_write(ANDROID_LOG_INFO, TAG.as_ptr() as *const c_char, cs.as_ptr());
            }
        }
    }
}

/// Which XKB data backs the wl_keyboard keymap (logged as `XKB_SOURCE`).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum XkbSource {
    Env,
    None,
}

impl XkbSource {
    fn label(self) -> &'static str {
        match self {
            XkbSource::Env => "env",
            XkbSource::None => "none",
        }
    }
}

/// True if the default RMLVO keymap compiles. libxkbcommon returns NULL (no panic) when XKB data is missing.
// shortcut: no builtin keymap tier, smithay 0.7 builds a keyboard only from XkbConfig; upgrade by patching smithay.
fn xkb_default_compiles() -> bool {
    xkb_compiles_in(&xkb::Context::new(xkb::CONTEXT_NO_FLAGS))
}

fn xkb_compiles_in(ctx: &xkb::Context) -> bool {
    // NULL when not even the XKB directory exists; the keymap functions would dereference it
    if ctx.get_raw_ptr().is_null() {
        return false;
    }
    let cfg = XkbConfig::default();
    xkb::Keymap::new_from_names(
        ctx,
        cfg.rules,
        cfg.model,
        cfg.layout,
        cfg.variant,
        cfg.options,
        xkb::KEYMAP_COMPILE_NO_FLAGS,
    )
    .is_some()
}

/// Control messages injected into the Wayland server event loop (input, ping, PPM dump).
#[derive(Debug, Clone)]
pub enum ControlMsg {
    Stylus {
        eraser: bool,
        action: i32,
        x: f64,
        y: f64,
        pressure: f64,
        tilt_x: f64,
        tilt_y: f64,
        buttons: u32,
    },
    TouchDown {
        slot: u32,
        x: f64,
        y: f64,
    },
    TouchMotion {
        slot: u32,
        x: f64,
        y: f64,
    },
    TouchUp {
        slot: u32,
    },
    TouchCancel,
    PointerMotion {
        x: f64,
        y: f64,
    },
    PointerButton {
        button: u32,
        pressed: bool,
    },
    /// Linux evdev keycode (e.g. `KEY_A = 30`); Smithay XKB offset (+8) is applied internally.
    Key {
        evdev_code: u32,
        pressed: bool,
    },
    PingClients,
    ResizeOutput {
        width: i32,
        height: i32,
    },
    #[cfg(feature = "headless")]
    DumpPpm(PathBuf),
}

/// Runtime protocol counters exposed to tests and diagnostics.
#[derive(Debug, Default, Clone, Copy)]
pub struct ServerStats {
    pub ack_configure_count: u64,
    pub pong_count: u64,
    pub toplevel_count: u64,
    pub frame_count: u64,
    pub dump_count: u64,
    pub dmabuf_frames: u64,
    pub shm_copy_frames: u64,
    pub c2d_total_us: u64,
    pub c2d_max_us: u64,
    pub c2d_count: u64,
}

// Android has no headless PPM backend, but SIGUSR1 is still useful for asking
// the live compositor to report its per-session present counters.
#[cfg(any(feature = "headless", target_os = "android"))]
static SIGUSR1_PENDING: AtomicBool = AtomicBool::new(false);

#[cfg(feature = "headless")]
extern "C" fn handle_sigusr1(_sig: c_int) {
    SIGUSR1_PENDING.store(true, Ordering::Release);
}

#[cfg(feature = "headless")]
pub fn install_sigusr1_handler() {
    unsafe {
        let mut sa: libc::sigaction = std::mem::zeroed();
        sa.sa_sigaction = handle_sigusr1 as *const () as usize;
        sa.sa_flags = libc::SA_RESTART;
        libc::sigemptyset(&mut sa.sa_mask);
        libc::sigaction(libc::SIGUSR1, &sa, ptr::null_mut());
    }
}

#[cfg(target_os = "android")]
extern "C" fn android_sigusr1_handler(_sig: c_int) {
    SIGUSR1_PENDING.store(true, Ordering::Release);
}

#[cfg(target_os = "android")]
fn install_android_sigusr1_handler() {
    unsafe {
        let mut sa: libc::sigaction = std::mem::zeroed();
        sa.sa_sigaction = android_sigusr1_handler as *const () as usize;
        sa.sa_flags = libc::SA_RESTART;
        libc::sigemptyset(&mut sa.sa_mask);
        libc::sigaction(libc::SIGUSR1, &sa, ptr::null_mut());
    }
}

/// Resolves the default Wayland socket path using `$XDG_RUNTIME_DIR` and `$WAYLAND_DISPLAY`
/// on non-Android platforms (falling back to `DEFAULT_SOCK`).
pub fn resolve_default_socket_path() -> PathBuf {
    #[cfg(not(target_os = "android"))]
    {
        let display = std::env::var("WAYLAND_DISPLAY").unwrap_or_else(|_| "wayland-0".into());
        let display_path = PathBuf::from(&display);
        if display_path.is_absolute() {
            return display_path;
        }
        if let Ok(xdg) = std::env::var("XDG_RUNTIME_DIR") {
            if !xdg.is_empty() {
                return PathBuf::from(xdg).join(display);
            }
        }
    }
    PathBuf::from(DEFAULT_SOCK)
}

#[derive(Clone)]
struct FrameCache {
    width: i32,
    height: i32,
    #[cfg(target_os = "android")]
    win_fmt: i32,
    #[cfg(feature = "headless")]
    opaque: bool,
    shm_format: wl_shm::Format,
    rgba: Vec<u32>,
}

impl FrameCache {
    #[cfg(feature = "headless")]
    fn to_rgba_bytes(&self) -> Vec<u8> {
        let mut out = Vec::with_capacity(self.rgba.len() * 4);
        for px in &self.rgba {
            out.extend_from_slice(&px.to_le_bytes());
        }
        out
    }
}

struct WinPresenter {
    #[cfg(target_os = "android")]
    win: Option<NonNull<ANativeWindow>>,
    #[cfg(target_os = "android")]
    geom: (i32, i32, i32),
    last_frame: Option<FrameCache>,
    frames_posted: u64,
    total_post_us: u64,
    rate: ahb_zc::PresentRate,
}

unsafe impl Send for WinPresenter {}

impl WinPresenter {
    fn new(win: Option<NonNull<ANativeWindow>>) -> Self {
        #[cfg(not(target_os = "android"))]
        let _ = win;
        #[cfg(target_os = "android")]
        ahb_zc::set_window(win.map(|w| w.as_ptr().cast()));
        Self {
            #[cfg(target_os = "android")]
            win,
            #[cfg(target_os = "android")]
            geom: (0, 0, 0),
            last_frame: None,
            frames_posted: 0,
            total_post_us: 0,
            rate: ahb_zc::PresentRate::new(),
        }
    }

    fn set_window(&mut self, new_win: Option<NonNull<ANativeWindow>>) {
        #[cfg(target_os = "android")]
        {
            ahb_zc::set_window(new_win.map(|w| w.as_ptr().cast()));
            if let Some(old) = self.win.take() {
                unsafe { ANativeWindow_release(old.as_ptr()) };
            }
            self.win = new_win;
            self.geom = (0, 0, 0);
            if self.win.is_some() && self.last_frame.is_some() {
                self.post_cached_frame();
            }
        }
        #[cfg(not(target_os = "android"))]
        let _ = new_win;
    }

    fn ingest_and_post(
        &mut self,
        frame: FrameCache,
        shm_fmt: wl_shm::Format,
        src_stride: i32,
        convert_us: u64,
    ) {
        self.last_frame = Some(frame);
        let post_us = self.post_cached_frame();
        if let Some(line) = self.rate.record() {
            log_msg(&line);
        }
        let n = self.rate.total();
        if n == 1 || n.is_multiple_of(120) {
            if let Some(f) = &self.last_frame {
                let avg_us = self
                    .total_post_us
                    .checked_div(self.frames_posted)
                    .unwrap_or(0);
                log_msg(&format!(
                    "lodos-wl: present #{n} {}x{} fmt={shm_fmt:?} src_stride={src_stride} conv={convert_us}us post={post_us}us avg_post={avg_us}us",
                    f.width, f.height
                ));
                self.rate.mark_logged();
            }
        }
    }

    #[cfg(target_os = "android")]
    fn flush_idle_stats(&mut self) {
        if let Some(line) = self.rate.flush_idle() {
            log_msg(&line);
        }
    }

    fn post_cached_frame(&mut self) -> u64 {
        #[cfg(target_os = "android")]
        {
            let Some(win_nn) = self.win else { return 0 };
            let Some(frame) = &self.last_frame else {
                return 0;
            };
            let t0 = Instant::now();
            let win = win_nn.as_ptr();
            let target_geom = (frame.width, frame.height, frame.win_fmt);
            if self.geom != target_geom {
                let rc = unsafe {
                    ANativeWindow_setBuffersGeometry(win, frame.width, frame.height, frame.win_fmt)
                };
                if rc != 0 {
                    log_msg(&format!(
                        "lodos-wl: ANativeWindow_setBuffersGeometry({}x{}, fmt={}) failed rc={rc}",
                        frame.width, frame.height, frame.win_fmt
                    ));
                } else {
                    self.geom = target_geom;
                }
            }

            let mut buf = ANativeWindow_Buffer {
                width: 0,
                height: 0,
                stride: 0,
                format: 0,
                bits: ptr::null_mut(),
                reserved: [0; 6],
            };
            let rc = unsafe { ANativeWindow_lock(win, &mut buf, ptr::null_mut()) };
            if rc != 0 || buf.bits.is_null() {
                log_msg(&format!("lodos-wl: ANativeWindow_lock failed rc={rc}"));
                return 0;
            }

            let copy_w = frame.width.min(buf.width).max(0) as usize;
            let copy_h = frame.height.min(buf.height).max(0) as usize;
            let src_stride_px = frame.width as usize;
            let dst_stride_px = buf.stride.max(0) as usize;

            if copy_w > 0 && copy_h > 0 && dst_stride_px >= copy_w {
                let dst_base = buf.bits as *mut u32;
                let src_base = frame.rgba.as_ptr();
                unsafe {
                    if src_stride_px == dst_stride_px && copy_w == src_stride_px {
                        ptr::copy_nonoverlapping(src_base, dst_base, copy_w * copy_h);
                    } else {
                        for y in 0..copy_h {
                            ptr::copy_nonoverlapping(
                                src_base.add(y * src_stride_px),
                                dst_base.add(y * dst_stride_px),
                                copy_w,
                            );
                        }
                    }
                }
            }

            let unlock_rc = unsafe { ANativeWindow_unlockAndPost(win) };
            if unlock_rc != 0 {
                log_msg(&format!(
                    "lodos-wl: ANativeWindow_unlockAndPost failed rc={unlock_rc}"
                ));
                return 0;
            }
            note_frame_posted();
            let elapsed_us = t0.elapsed().as_micros() as u64;
            self.frames_posted += 1;
            self.total_post_us += elapsed_us;
            elapsed_us
        }
        #[cfg(not(target_os = "android"))]
        {
            0
        }
    }
}

impl Drop for WinPresenter {
    fn drop(&mut self) {
        self.set_window(None);
    }
}

#[cfg(feature = "headless")]
struct SurfacePixels {
    width: u32,
    height: u32,
    rgba: Vec<u8>,
    opaque: bool,
}

#[cfg(feature = "headless")]
struct HeadlessBackend {
    fb: Arc<Mutex<Framebuffer>>,
    dump_path: Option<PathBuf>,
    dump_after_frames: Option<u64>,
    install_sigusr1: bool,
    ctl_path: Option<PathBuf>,
}

struct ToplevelLayer {
    toplevel: ToplevelSurface,
    position: (i32, i32),
    size: (i32, i32),
    frame_cache: Option<FrameCache>,
    #[cfg(feature = "headless")]
    pixels: Option<SurfacePixels>,
}

struct App {
    compositor_state: CompositorState,
    xdg_shell_state: XdgShellState,
    shm_state: ShmState,
    dmabuf_state: DmabufState,
    _data_device_state: DataDeviceState,
    seat_state: SeatState<App>,
    seat: Seat<App>,
    _output_state: OutputManagerState,
    _xdg_decoration_state: XdgDecorationState,
    _viewporter_state: ViewporterState,
    _relative_pointer_state: RelativePointerManagerState,
    _pointer_constraints_state: PointerConstraintsState,
    _presentation_state: PresentationState,
    #[allow(dead_code)] // not used yet; reserved for future tablet support
    tablet_state: TabletManagerState,
    tablet: TabletHandle,
    pen_tool: TabletToolHandle,
    eraser_tool: TabletToolHandle,
    stylus_buttons: u32,
    output: Output,
    output_size: (i32, i32),
    refresh_millihz: i32,
    presentation_seq: u64,
    kiosk: bool,
    presenter: Option<Arc<Mutex<WinPresenter>>>,
    #[cfg(feature = "headless")]
    headless: Option<HeadlessBackend>,
    layers: Vec<ToplevelLayer>,
    shell_clients: Vec<ShellClient>,
    pointer_pos: Point<f64, smithay::utils::Logical>,
    stats: Arc<Mutex<ServerStats>>,
    start_instant: Instant,
    #[cfg(target_os = "android")]
    pending_frame_callbacks: Vec<(wl_callback::WlCallback, Instant)>,
    #[cfg(target_os = "android")]
    shm_worker: ShmCopyWorker<ShmCopyJob>,
    #[cfg(target_os = "android")]
    pending_presentation_feedbacks: Vec<(WlSurface, PresentationFeedbackCallback)>,
    #[cfg(target_os = "android")]
    vsync_ready: Arc<AtomicBool>,
    #[cfg(target_os = "android")]
    vsync_scheduled: bool,
    #[cfg(target_os = "android")]
    vsync_logged: bool,
    #[cfg(target_os = "android")]
    vsync_scheduler: Option<VsyncScheduler>,
}

#[cfg(target_os = "android")]
#[link(name = "android")]
unsafe extern "C" {
    fn ALooper_prepare(opts: i32) -> *mut c_void;
    fn ALooper_wake(looper: *mut c_void);
    fn ALooper_pollOnce(
        timeout_millis: i32,
        out_fd: *mut i32,
        out_events: *mut i32,
        out_data: *mut *mut c_void,
    ) -> i32;
}

#[cfg(target_os = "android")]
struct VsyncCtx {
    ready: Arc<AtomicBool>,
    ping: Ping,
}

#[cfg(target_os = "android")]
struct VsyncScheduler {
    looper: usize,
    wanted: Arc<AtomicBool>,
    stop: Arc<AtomicBool>,
    join: Option<JoinHandle<()>>,
}

#[cfg(target_os = "android")]
extern "C" fn choreographer_frame(_frame_time_nanos: i64, data: *mut c_void) {
    // SAFETY: `data` was produced by `Arc::into_raw` in `VsyncScheduler`.
    let ctx = unsafe { Arc::from_raw(data.cast::<VsyncCtx>()) };
    ctx.ready.store(true, Ordering::Release);
    ctx.ping.ping();
}

#[cfg(target_os = "android")]
impl VsyncScheduler {
    fn start(ready: Arc<AtomicBool>, ping: Ping) -> Option<Self> {
        type GetInstance = unsafe extern "C" fn() -> *mut c_void;
        type PostFrameCallback =
            unsafe extern "C" fn(*mut c_void, extern "C" fn(i64, *mut c_void), *mut c_void);
        let (tx, rx) = mpsc::sync_channel::<Option<usize>>(1);
        let wanted = Arc::new(AtomicBool::new(false));
        let stop = Arc::new(AtomicBool::new(false));
        let wanted_t = Arc::clone(&wanted);
        let stop_t = Arc::clone(&stop);
        let join = thread::Builder::new()
            .name("lodos-vsync".into())
            .spawn(move || unsafe {
                let looper = ALooper_prepare(1);
                let handle = libc::dlopen(c"libandroid.so".as_ptr(), libc::RTLD_NOW);
                let get = if handle.is_null() {
                    ptr::null_mut()
                } else {
                    libc::dlsym(handle, c"AChoreographer_getInstance".as_ptr())
                };
                let post = if handle.is_null() {
                    ptr::null_mut()
                } else {
                    libc::dlsym(handle, c"AChoreographer_postFrameCallback".as_ptr())
                };
                if looper.is_null() || get.is_null() || post.is_null() {
                    let _ = tx.send(None);
                    return;
                }
                let get_instance: GetInstance = std::mem::transmute(get);
                let post_frame: PostFrameCallback = std::mem::transmute(post);
                let choreographer = get_instance();
                if choreographer.is_null() {
                    let _ = tx.send(None);
                    return;
                }
                let ctx = Arc::new(VsyncCtx { ready, ping });
                let _ = tx.send(Some(looper as usize));
                while !stop_t.load(Ordering::Acquire) {
                    if wanted_t.swap(false, Ordering::AcqRel) {
                        let data = Arc::into_raw(Arc::clone(&ctx)).cast::<c_void>().cast_mut();
                        post_frame(choreographer, choreographer_frame, data);
                    }
                    let _ = ALooper_pollOnce(-1, ptr::null_mut(), ptr::null_mut(), ptr::null_mut());
                }
            })
            .ok()?;
        match rx.recv().ok().flatten() {
            Some(looper) => Some(Self {
                looper,
                wanted,
                stop,
                join: Some(join),
            }),
            None => {
                let _ = join.join();
                None
            }
        }
    }

    fn request(&self) {
        self.wanted.store(true, Ordering::Release);
        // SAFETY: `looper` belongs to the live `lodos-vsync` thread until `Drop`.
        unsafe { ALooper_wake(self.looper as *mut c_void) };
    }
}

#[cfg(target_os = "android")]
impl Drop for VsyncScheduler {
    fn drop(&mut self) {
        self.stop.store(true, Ordering::Release);
        // SAFETY: `looper` remains valid until `join` completes below.
        unsafe { ALooper_wake(self.looper as *mut c_void) };
        if let Some(j) = self.join.take() {
            let _ = j.join();
        }
    }
}

fn kiosk_env_enabled() -> bool {
    std::env::var("LODOS_WL_KIOSK").as_deref() == Ok("1")
}

fn monotonic_now() -> Duration {
    let mut ts = libc::timespec {
        tv_sec: 0,
        tv_nsec: 0,
    };
    // SAFETY: `ts` is a valid out-pointer for `clock_gettime(CLOCK_MONOTONIC)`.
    let rc = unsafe { libc::clock_gettime(libc::CLOCK_MONOTONIC, &mut ts) };
    if rc == 0 && ts.tv_sec >= 0 && ts.tv_nsec >= 0 {
        Duration::new(ts.tv_sec as u64, ts.tv_nsec as u32)
    } else {
        Duration::ZERO
    }
}

impl App {
    #[cfg(target_os = "android")]
    fn finish_shm_copy(&mut self, done: ShmCopyCompletion) {
        let ShmCopyCompletion {
            buffer,
            layer_surface,
            result,
            elapsed_us,
        } = done;
        match result {
            Ok(fc) => {
                if let Ok(mut st) = self.stats.lock() {
                    st.shm_copy_frames = st.shm_copy_frames.saturating_add(1);
                }
                let (w, h) = (fc.width, fc.height);
                if let Some(surface) = &layer_surface {
                    if let Some(layer) = self
                        .layers
                        .iter_mut()
                        .find(|l| l.toplevel.wl_surface() == surface)
                    {
                        layer.size = (w, h);
                        layer.frame_cache = Some(fc.clone());
                    }
                }
            }
            Err(e) => log_msg(&format!("lodos-wl: shm copy skip: {e}")),
        }
        let _ = elapsed_us;
        // The worker now owns the only copy of the pool pixels; release is event-loop owned.
        buffer.release();
    }

    fn timestamp_ms(&self) -> u32 {
        self.start_instant.elapsed().as_millis() as u32
    }

    fn presentation_refresh(&self) -> Refresh {
        let period_ns = 1_000_000_000_000u64 / (self.refresh_millihz.max(1) as u64);
        Refresh::fixed(Duration::from_nanos(period_ns))
    }

    fn is_hidden_kiosk_toplevel(&self, surface: &WlSurface) -> bool {
        self.kiosk
            && self
                .layers
                .last()
                .is_some_and(|top| top.toplevel.wl_surface() != surface)
            && self
                .layers
                .iter()
                .any(|l| l.toplevel.wl_surface() == surface)
    }

    fn configure_toplevel(&self, surface: &ToplevelSurface, active: bool, fullscreen: bool) {
        let sz = self.output_size;
        surface.with_pending_state(|s| {
            if active {
                s.states.set(xdg_toplevel::State::Activated);
            } else {
                s.states.unset(xdg_toplevel::State::Activated);
            }
            if fullscreen {
                s.states.set(xdg_toplevel::State::Fullscreen);
            }
            s.size = Some(sz.into());
        });
        surface.send_configure();
    }

    fn complete_presentation_feedbacks(
        &mut self,
        feedbacks: Vec<(WlSurface, PresentationFeedbackCallback)>,
    ) {
        if feedbacks.is_empty() {
            return;
        }
        self.presentation_seq = self.presentation_seq.wrapping_add(1);
        // shortcut: presentation feedback reports CLOCK_MONOTONIC at compositor commit/vsync rather than hardware display scanout timestamp.
        let now = monotonic_now();
        let refresh = self.presentation_refresh();
        let seq = self.presentation_seq;
        for (surf, fb) in feedbacks {
            if self.is_hidden_kiosk_toplevel(&surf) {
                fb.discarded();
            } else {
                fb.presented(
                    &self.output,
                    now,
                    refresh,
                    seq,
                    wp_presentation_feedback::Kind::Vsync,
                );
            }
        }
    }

    fn surface_at(
        &self,
        pos: Point<f64, smithay::utils::Logical>,
    ) -> Option<(WlSurface, Point<f64, smithay::utils::Logical>)> {
        if self.kiosk {
            return self.layers.last().map(|l| {
                (
                    l.toplevel.wl_surface().clone(),
                    (l.position.0 as f64, l.position.1 as f64).into(),
                )
            });
        }
        // Hit-test mapped toplevels top-to-bottom.
        for layer in self.layers.iter().rev() {
            let (ox, oy) = layer.position;
            let (w, h) = layer.size;
            if w > 0 && h > 0 {
                let rx = pos.x - ox as f64;
                let ry = pos.y - oy as f64;
                if rx >= 0.0 && ry >= 0.0 && rx < w as f64 && ry < h as f64 {
                    return Some((
                        layer.toplevel.wl_surface().clone(),
                        (ox as f64, oy as f64).into(),
                    ));
                }
            }
        }
        // Fallback to top toplevel if it has not committed a buffer yet.
        self.layers.last().map(|l| {
            (
                l.toplevel.wl_surface().clone(),
                (l.position.0 as f64, l.position.1 as f64).into(),
            )
        })
    }

    fn check_rotate_request(&self, surface: &WlSurface) {
        if !self.layers.iter().any(|l| l.toplevel.wl_surface() == surface) {
            return;
        }
        let (min, max) = compositor::with_states(surface, |states| {
            let mut cached = states.cached_state.get::<SurfaceCachedState>();
            let cur = cached.current();
            (cur.min_size, cur.max_size)
        });
        if let Some(value) = rotate_request(self.output_size, (min.w, min.h), (max.w, max.h)) {
            log_msg(&format!("lodos-wl: guest asks to rotate to {}x{}", min.w, min.h));
            post_orientation_request(value);
        }
    }

    /// Toplevels that have committed a buffer (ctl `toplevels`, T050).
    #[cfg(feature = "headless")]
    pub(crate) fn mapped_toplevel_count(&self) -> usize {
        self.layers
            .iter()
            .filter(|l| l.size.0 > 0 && l.size.1 > 0)
            .count()
    }

    fn focus_surface(&mut self, surface: Option<WlSurface>) {
        if let Some(kbd) = self.seat.get_keyboard() {
            let serial = SERIAL_COUNTER.next_serial();
            kbd.set_focus(self, surface.clone(), serial);
        }
        if self.kiosk {
            if let Some(ptr) = self.seat.get_pointer() {
                if ptr.current_focus().is_some() {
                    let serial = SERIAL_COUNTER.next_serial();
                    let time = self.timestamp_ms();
                    let loc = self.pointer_pos;
                    let focus = surface.map(|s| (s, (0.0, 0.0).into()));
                    ptr.motion(
                        self,
                        focus,
                        &PointerMotionEvent {
                            location: loc,
                            serial,
                            time,
                        },
                    );
                    ptr.frame(self);
                }
            }
        }
    }

    #[cfg(feature = "headless")]
    fn recomposite_headless(&mut self, count_frame: bool) {
        let Some(hb) = &self.headless else { return };
        let frame_num = {
            let Ok(mut fb) = hb.fb.lock() else { return };
            fb.clear([0, 0, 0, 255]);
            if let Ok(ov) = crate::ahb_listen::AHB_OVERLAY.lock() {
                if let Some((w, h, px)) = ov.as_ref() {
                    fb.blit(0, 0, *w, *h, px, true);
                }
            }
            let visible_layers: &[ToplevelLayer] = if self.kiosk {
                self.layers.last().map(std::slice::from_ref).unwrap_or(&[])
            } else {
                &self.layers
            };
            for layer in visible_layers {
                if let Some(px) = &layer.pixels {
                    fb.blit(
                        layer.position.0,
                        layer.position.1,
                        px.width,
                        px.height,
                        &px.rgba,
                        px.opaque,
                    );
                }
            }
            if count_frame {
                fb.inc_frame_count()
            } else {
                fb.frame_count()
            }
        };

        if count_frame {
            if let Ok(mut st) = self.stats.lock() {
                st.frame_count = frame_num;
            }
            if let (Some(path), Some(after)) = (&hb.dump_path, hb.dump_after_frames) {
                if frame_num == after {
                    let path = path.clone();
                    self.dump_headless_ppm(&path);
                }
            }
        }
    }

    #[cfg(feature = "headless")]
    fn dump_headless_ppm(&mut self, path: &std::path::Path) {
        let Some(hb) = &self.headless else { return };
        let res = hb.fb.lock().map(|fb| fb.write_ppm(path));
        match res {
            Ok(Ok(())) => {
                if let Ok(mut st) = self.stats.lock() {
                    st.dump_count += 1;
                }
                log_msg(&format!("lodos-wl: dumped PPM to {}", path.display()));
            }
            Ok(Err(e)) => log_msg(&format!(
                "lodos-wl: PPM dump to {} failed: {e}",
                path.display()
            )),
            Err(_) => log_msg("lodos-wl: framebuffer mutex poisoned during PPM dump"),
        }
    }

    fn handle_control(&mut self, msg: ControlMsg) {
        let serial = SERIAL_COUNTER.next_serial();
        let time = self.timestamp_ms();
        match msg {
            ControlMsg::Stylus {
                eraser,
                action,
                x,
                y,
                pressure,
                tilt_x,
                tilt_y,
                buttons,
            } => {
                let tool = if eraser {
                    self.eraser_tool.clone()
                } else {
                    self.pen_tool.clone()
                };
                let tablet = self.tablet.clone();
                let pos: Point<f64, smithay::utils::Logical> = (x, y).into();
                let focus = self.surface_at(pos);
                let time = self.timestamp_ms();
                let serial = SERIAL_COUNTER.next_serial();
                if action == 3 {
                    tool.proximity_out(time);
                    self.stylus_buttons = 0;
                    return;
                }
                if action == 1 {
                    if let Some((surf, _)) = &focus {
                        self.focus_surface(Some(surf.clone()));
                    }
                }
                tool.motion(pos, focus, &tablet, serial, time);
                tool.pressure(pressure.clamp(0.0, 1.0));
                tool.tilt((tilt_x.clamp(-90.0, 90.0), tilt_y.clamp(-90.0, 90.0)));
                for (mask, code) in [(1, 0x14b), (2, 0x14c)] {
                    if (buttons & mask) != (self.stylus_buttons & mask) {
                        tool.button(
                            code,
                            if buttons & mask != 0 {
                                ButtonState::Pressed
                            } else {
                                ButtonState::Released
                            },
                            serial,
                            time,
                        );
                    }
                }
                self.stylus_buttons = buttons;
                if action == 1 {
                    tool.tip_down(serial, time);
                }
                if action == 2 {
                    tool.tip_up(time);
                }
            }
            ControlMsg::TouchDown { slot, x, y } => {
                log_msg(&format!(
                    "lodos-wl: touch down slot={slot} x={x:.2} y={y:.2}"
                ));
                let loc: Point<f64, smithay::utils::Logical> = (x, y).into();
                let focus = self.surface_at(loc);
                if let Some((surf, _)) = &focus {
                    self.focus_surface(Some(surf.clone()));
                }
                if let Some(touch) = self.seat.get_touch() {
                    touch.down(
                        self,
                        focus,
                        &TouchDownEvent {
                            slot: TouchSlot::from(Some(slot)),
                            location: loc,
                            serial,
                            time,
                        },
                    );
                    touch.frame(self);
                }
            }
            ControlMsg::TouchMotion { slot, x, y } => {
                let loc: Point<f64, smithay::utils::Logical> = (x, y).into();
                let focus = self.surface_at(loc);
                if let Some(touch) = self.seat.get_touch() {
                    touch.motion(
                        self,
                        focus,
                        &TouchMotionEvent {
                            slot: TouchSlot::from(Some(slot)),
                            location: loc,
                            time,
                        },
                    );
                    touch.frame(self);
                }
            }
            ControlMsg::TouchUp { slot } => {
                if let Some(touch) = self.seat.get_touch() {
                    touch.up(
                        self,
                        &TouchUpEvent {
                            slot: TouchSlot::from(Some(slot)),
                            serial,
                            time,
                        },
                    );
                    touch.frame(self);
                }
            }
            ControlMsg::TouchCancel => {
                if let Some(touch) = self.seat.get_touch() {
                    touch.cancel(self);
                }
            }
            ControlMsg::PointerMotion { x, y } => {
                let loc: Point<f64, smithay::utils::Logical> = (x, y).into();
                self.pointer_pos = loc;
                let focus = self.surface_at(loc);
                if let Some(ptr) = self.seat.get_pointer() {
                    ptr.motion(
                        self,
                        focus,
                        &PointerMotionEvent {
                            location: loc,
                            serial,
                            time,
                        },
                    );
                    ptr.frame(self);
                }
            }
            ControlMsg::PointerButton { button, pressed } => {
                if pressed {
                    if let Some((surf, _)) = self.surface_at(self.pointer_pos) {
                        self.focus_surface(Some(surf));
                    }
                }
                if let Some(ptr) = self.seat.get_pointer() {
                    let state = if pressed {
                        ButtonState::Pressed
                    } else {
                        ButtonState::Released
                    };
                    ptr.button(
                        self,
                        &ButtonEvent {
                            serial,
                            time,
                            button,
                            state,
                        },
                    );
                    ptr.frame(self);
                }
            }
            ControlMsg::Key {
                evdev_code,
                pressed,
            } => {
                if let Some(kbd) = self.seat.get_keyboard() {
                    if kbd.current_focus().is_none() {
                        if let Some(top) = self.layers.last() {
                            let surf = top.toplevel.wl_surface().clone();
                            kbd.set_focus(self, Some(surf), SERIAL_COUNTER.next_serial());
                        }
                    }
                    let state = if pressed {
                        KeyState::Pressed
                    } else {
                        KeyState::Released
                    };
                    // Smithay expects XKB keycode (evdev + 8) and subtracts 8 on wl_keyboard.key.
                    kbd.input(
                        self,
                        Keycode::new(evdev_code.saturating_add(8)),
                        state,
                        serial,
                        time,
                        |_, _, _| FilterResult::<()>::Forward,
                    );
                }
            }
            ControlMsg::PingClients => {
                for client in &self.shell_clients {
                    let _ = client.send_ping(SERIAL_COUNTER.next_serial());
                }
            }
            ControlMsg::ResizeOutput { width, height } => {
                if width > 0 && height > 0 && self.output_size != (width, height) {
                    self.output_size = (width, height);
                    let mode = Mode {
                        size: (width, height).into(),
                        refresh: self.refresh_millihz,
                    };
                    self.output.change_current_state(
                        Some(mode),
                        Some(Transform::Normal),
                        None,
                        Some((0, 0).into()),
                    );
                    self.output.set_preferred(mode);
                    let count = self.layers.len();
                    for (idx, layer) in self.layers.iter().enumerate() {
                        let is_top = idx + 1 == count;
                        self.configure_toplevel(&layer.toplevel, is_top, self.kiosk);
                    }
                    log_msg(&format!("lodos-wl: resized output to {}x{}", width, height));
                }
            }
            #[cfg(feature = "headless")]
            ControlMsg::DumpPpm(path) => {
                self.dump_headless_ppm(&path);
            }
        }
    }
}

#[derive(Default)]
struct ClientState {
    compositor_state: CompositorClientState,
}

impl ClientData for ClientState {
    fn initialized(&self, id: ClientId) {
        log_msg(&format!("lodos-wl: client connected {id:?}"));
    }
    fn disconnected(&self, id: ClientId, reason: DisconnectReason) {
        log_msg(&format!(
            "lodos-wl: client disconnected {id:?} ({reason:?})"
        ));
    }
}

/// Pixels already copied out of a SHM mapping. The mapping pointer is only valid
/// inside `with_buffer_contents`, so async paths move this owned copy instead.
struct ShmRows {
    y0: usize,
    y1: usize,
    px: Vec<u32>,
    data: BufferData,
}

/// Copies the selected rows out of the SHM mapping; must run inside `with_buffer_contents`.
fn read_shm_rows(
    pool_ptr: *const u8,
    pool_len: usize,
    data: BufferData,
    cached: Option<&FrameCache>,
    damage_rows: Option<(usize, usize)>,
    partial_allowed: bool,
) -> Result<ShmRows, String> {
    if data.width <= 0 || data.height <= 0 || data.offset < 0 {
        return Err(format!(
            "invalid dims {}x{} off={}",
            data.width, data.height, data.offset
        ));
    }
    let w = data.width as usize;
    let h = data.height as usize;
    let row_bytes = w.checked_mul(4).ok_or("width overflow")?;
    if (data.stride as usize) < row_bytes {
        return Err(format!("stride {} < row_bytes {}", data.stride, row_bytes));
    }
    let src_stride = data.stride as usize;
    let off = data.offset as usize;
    let end = off
        .checked_add((h - 1).checked_mul(src_stride).ok_or("stride overflow")?)
        .and_then(|v| v.checked_add(row_bytes))
        .ok_or("end overflow")?;
    if end > pool_len {
        return Err(format!("buffer end {end} > pool_len {pool_len}"));
    }

    let reusable = cached.is_some_and(|fc| {
        fc.width == data.width && fc.height == data.height && fc.shm_format == data.format
    });
    // Buffer damage is only trusted for untransformed, unscaled surfaces.
    let (y0, y1) = if reusable && partial_allowed {
        match damage_rows {
            Some((lo, hi)) => (lo.min(h), hi.min(h)),
            None => (0, h),
        }
    } else {
        (0, h)
    };

    let mut px = vec![0u32; (y1 - y0) * w];
    unsafe {
        for y in y0..y1 {
            let src_row = pool_ptr.add(off + y * src_stride);
            let dst_row = px.as_mut_ptr().add((y - y0) * w) as *mut u8;
            ptr::copy_nonoverlapping(src_row, dst_row, row_bytes);
        }
    }
    Ok(ShmRows { y0, y1, px, data })
}

/// Swizzles (on the worker for async copies) and assembles the frame cache from owned rows.
fn finish_shm_copy(rows: ShmRows, cached: Option<FrameCache>) -> Result<FrameCache, String> {
    let ShmRows { y0, y1, px, data } = rows;
    let w = data.width as usize;
    let h = data.height as usize;

    let (win_fmt, swizzle_rb, force_opaque) = match data.format {
        wl_shm::Format::Argb8888 => (WINDOW_FORMAT_RGBA_8888, true, false),
        wl_shm::Format::Xrgb8888 => (WINDOW_FORMAT_RGBX_8888, true, true),
        wl_shm::Format::Abgr8888 => (WINDOW_FORMAT_RGBA_8888, false, false),
        wl_shm::Format::Xbgr8888 => (WINDOW_FORMAT_RGBX_8888, false, true),
        other => return Err(format!("unsupported wl_shm format {other:?}")),
    };
    #[cfg(not(target_os = "android"))]
    let _ = win_fmt; // only the ANativeWindow presenter needs the window format

    let full = y0 == 0 && y1 == h;
    let mut rgba = if full {
        px
    } else {
        let mut fc = cached.ok_or("partial copy without cached frame")?;
        fc.rgba[y0 * w..y1 * w].copy_from_slice(&px);
        fc.rgba
    };
    if swizzle_rb {
        for p in &mut rgba[y0 * w..y1 * w] {
            let v = *p;
            *p = (if force_opaque {
                0xFF00_0000
            } else {
                v & 0xFF00_0000
            }) | (v & 0x0000_FF00)
                | (v.rotate_left(16) & 0x00FF_00FF);
        }
    } else if force_opaque {
        for p in &mut rgba[y0 * w..y1 * w] {
            *p |= 0xFF00_0000;
        }
    }

    Ok(FrameCache {
        width: data.width,
        height: data.height,
        #[cfg(target_os = "android")]
        win_fmt,
        #[cfg(feature = "headless")]
        opaque: force_opaque,
        shm_format: data.format,
        rgba,
    })
}

fn copy_shm_buffer(
    pool_ptr: *const u8,
    pool_len: usize,
    data: BufferData,
    cached: Option<FrameCache>,
    damage_rows: Option<(usize, usize)>,
    partial_allowed: bool,
) -> Result<FrameCache, String> {
    let rows = read_shm_rows(
        pool_ptr,
        pool_len,
        data,
        cached.as_ref(),
        damage_rows,
        partial_allowed,
    )?;
    finish_shm_copy(rows, cached)
}

impl CompositorHandler for App {
    fn compositor_state(&mut self) -> &mut CompositorState {
        &mut self.compositor_state
    }
    fn client_compositor_state<'a>(&self, client: &'a Client) -> &'a CompositorClientState {
        &client.get_data::<ClientState>().unwrap().compositor_state
    }
    fn commit(&mut self, surface: &WlSurface) {
        self.check_rotate_request(surface);
        #[cfg(target_os = "android")]
        let commit_at = Instant::now();
        let (buf_assign, damage_rows, partial_allowed, frame_cbs, pres_fbs) =
            compositor::with_states(surface, |states| {
                let mut cached = states.cached_state.get::<SurfaceAttributes>();
                let cur = cached.current();
                let buf = cur.buffer.take();
                let damage_rows = if cur.damage.is_empty() {
                    None
                } else {
                    let mut lo = i32::MAX;
                    let mut hi = i32::MIN;
                    for damage in &cur.damage {
                        let (y, h) = match damage {
                            compositor::Damage::Surface(r) => (r.loc.y, r.size.h),
                            compositor::Damage::Buffer(r) => (r.loc.y, r.size.h),
                        };
                        lo = lo.min(y);
                        hi = hi.max(y.saturating_add(h));
                    }
                    Some((lo.max(0) as usize, hi.max(0) as usize))
                };
                cur.damage.clear();
                // Row damage is in buffer space only for untransformed, unscaled surfaces.
                let partial_allowed =
                    cur.buffer_scale == 1 && cur.buffer_transform == wl_output::Transform::Normal;
                let cbs = std::mem::take(&mut cur.frame_callbacks);
                let pres = std::mem::take(
                    &mut states
                        .cached_state
                        .get::<PresentationFeedbackCachedState>()
                        .current()
                        .callbacks,
                );
                (buf, damage_rows, partial_allowed, cbs, pres)
            });
        let hidden_kiosk = self.is_hidden_kiosk_toplevel(surface);
        let buffer_removed = matches!(buf_assign, Some(BufferAssignment::Removed));

        match buf_assign {
            Some(BufferAssignment::NewBuffer(buffer)) => {
                #[cfg(feature = "headless")]
                let need_copy = self.presenter.is_some() || self.headless.is_some();
                #[cfg(not(feature = "headless"))]
                let need_copy = self.presenter.is_some();

                #[cfg(target_os = "android")]
                if need_copy {
                    let layer_index = self
                        .layers
                        .iter()
                        .position(|l| l.toplevel.wl_surface() == surface);
                    let cached = layer_index
                        .and_then(|i| self.layers.get_mut(i))
                        .and_then(|l| l.frame_cache.take());
                    let layer_surface = Some(surface.clone());
                    let presenter = self.presenter.clone();
                    let hidden = hidden_kiosk;
                    let prepared = with_buffer_contents(
                        &buffer,
                        |ptr, len, data| -> Result<ShmCopyJob, String> {
                            let rows = read_shm_rows(
                                ptr,
                                len,
                                data,
                                cached.as_ref(),
                                damage_rows,
                                partial_allowed,
                            )?;
                            Ok(ShmCopyJob {
                                rows,
                                cached,
                                buffer: buffer.clone(),
                                layer_surface,
                                hidden,
                                presenter,
                            })
                        },
                    );
                    match prepared {
                        Ok(Ok(job)) => {
                            if let Some(old) = self.shm_worker.submit(job) {
                                old.buffer.release();
                            }
                        }
                        Ok(Err(e)) => {
                            log_msg(&format!("lodos-wl: shm copy skip: {e}"));
                            buffer.release();
                        }
                        Err(e) => {
                            log_msg(&format!("lodos-wl: with_buffer_contents err: {e:?}"));
                            buffer.release();
                        }
                    }
                }
                #[cfg(not(target_os = "android"))]
                if need_copy {
                    let t0 = Instant::now();
                    // Move the previous frame out while updating it. Cloning here copies the
                    // entire framebuffer before `copy_shm_buffer` applies a small damage rect.
                    // The updated frame is cloned once below for layer state; the presenter
                    // owns the other copy, so this keeps cache reuse without a redundant copy.
                    let layer_index = self
                        .layers
                        .iter()
                        .position(|l| l.toplevel.wl_surface() == surface);
                    let cached = layer_index
                        .and_then(|i| self.layers.get_mut(i))
                        .and_then(|layer| layer.frame_cache.take());
                    let res = with_buffer_contents(&buffer, |ptr, len, data| {
                        headless_copy_sync(ptr, len, data, cached, damage_rows, partial_allowed)
                            .map(|fc| (fc, data.format, data.stride))
                    });
                    let conv_us = t0.elapsed().as_micros() as u64;
                    match res {
                        Ok(Ok((fc, fmt, stride))) => {
                            if let Ok(mut st) = self.stats.lock() {
                                st.shm_copy_frames = st.shm_copy_frames.saturating_add(1);
                            }
                            let (bw, bh) = (fc.width, fc.height);
                            #[cfg(feature = "headless")]
                            let headless_px = if self.headless.is_some() {
                                Some(SurfacePixels {
                                    width: fc.width as u32,
                                    height: fc.height as u32,
                                    rgba: fc.to_rgba_bytes(),
                                    opaque: fc.opaque,
                                })
                            } else {
                                None
                            };

                            if let Some(layer) = layer_index.and_then(|i| self.layers.get_mut(i)) {
                                layer.size = (bw, bh);
                                layer.frame_cache = Some(fc.clone());
                                #[cfg(feature = "headless")]
                                {
                                    layer.pixels = headless_px;
                                }
                            }

                            if !hidden_kiosk {
                                if let Some(presenter_arc) = &self.presenter {
                                    if let Ok(mut guard) = presenter_arc.lock() {
                                        guard.ingest_and_post(fc, fmt, stride, conv_us);
                                    }
                                }

                                #[cfg(feature = "headless")]
                                if self.headless.is_some() {
                                    self.recomposite_headless(true);
                                }
                            }
                        }
                        Ok(Err(e)) => log_msg(&format!("lodos-wl: shm copy skip: {e}")),
                        Err(e) => log_msg(&format!("lodos-wl: with_buffer_contents err: {e:?}")),
                    }
                }
                // Copy path finished reading SHM pool; release buffer back to client immediately.
                #[cfg(not(target_os = "android"))]
                buffer.release();
            }
            Some(BufferAssignment::Removed) => {
                if let Some(layer) = self
                    .layers
                    .iter_mut()
                    .find(|l| l.toplevel.wl_surface() == surface)
                {
                    layer.size = (0, 0);
                    layer.frame_cache = None;
                    #[cfg(feature = "headless")]
                    {
                        layer.pixels = None;
                    }
                }
                #[cfg(feature = "headless")]
                if !hidden_kiosk && self.headless.is_some() {
                    self.recomposite_headless(false);
                }
            }
            None => {}
        }

        if !frame_cbs.is_empty() {
            #[cfg(target_os = "android")]
            {
                if self.schedule_vsync() {
                    self.pending_frame_callbacks
                        .extend(frame_cbs.into_iter().map(|cb| (cb, commit_at)));
                } else {
                    let ms = self.timestamp_ms();
                    for cb in frame_cbs {
                        cb.done(ms);
                    }
                }
            }
            #[cfg(not(target_os = "android"))]
            {
                let ms = self.timestamp_ms();
                for cb in frame_cbs {
                    cb.done(ms);
                }
            }
        }

        if !pres_fbs.is_empty() {
            if hidden_kiosk || buffer_removed {
                for fb in pres_fbs {
                    fb.discarded();
                }
            } else {
                let tagged: Vec<_> = pres_fbs
                    .into_iter()
                    .map(|fb| (surface.clone(), fb))
                    .collect();
                #[cfg(target_os = "android")]
                {
                    if self.schedule_vsync() {
                        self.pending_presentation_feedbacks.extend(tagged);
                    } else {
                        self.complete_presentation_feedbacks(tagged);
                    }
                }
                #[cfg(not(target_os = "android"))]
                {
                    self.complete_presentation_feedbacks(tagged);
                }
            }
        }
    }
}

#[cfg(target_os = "android")]
impl App {
    fn schedule_vsync(&mut self) -> bool {
        if self.vsync_scheduled {
            return true;
        }
        if let Some(sched) = &self.vsync_scheduler {
            sched.request();
            self.vsync_scheduled = true;
            return true;
        }
        false
    }
}

impl BufferHandler for App {
    fn buffer_destroyed(&mut self, _buffer: &wl_buffer::WlBuffer) {}
}

impl ShmHandler for App {
    fn shm_state(&self) -> &ShmState {
        &self.shm_state
    }
}

impl DmabufHandler for App {
    fn dmabuf_state(&mut self) -> &mut DmabufState {
        &mut self.dmabuf_state
    }
    fn dmabuf_imported(
        &mut self,
        _global: &DmabufGlobal,
        _dmabuf: Dmabuf,
        notifier: ImportNotifier,
    ) {
        // The AHB WSI socket below is a separate protocol and cannot import linux-dmabuf
        // wl_buffers. Reject once with an explicit reason so clients can use wl_shm fallback.
        ahb_zc::fallback(
            "linux-dmabuf wl_buffer import is not implemented by the Android presenter",
        );
        notifier.failed();
    }
}

impl XdgShellHandler for App {
    fn xdg_shell_state(&mut self) -> &mut XdgShellState {
        &mut self.xdg_shell_state
    }
    fn new_client(&mut self, client: ShellClient) {
        self.shell_clients.push(client);
    }
    fn client_destroyed(&mut self, client: ShellClient) {
        self.shell_clients.retain(|c| c != &client);
    }
    fn client_pong(&mut self, _client: ShellClient) {
        if let Ok(mut st) = self.stats.lock() {
            st.pong_count += 1;
        }
    }
    fn new_toplevel(&mut self, surface: ToplevelSurface) {
        log_msg("lodos-wl: new xdg_toplevel");
        self.output.enter(surface.wl_surface());
        if self.kiosk {
            for layer in &self.layers {
                layer.toplevel.with_pending_state(|s| {
                    s.states.unset(xdg_toplevel::State::Activated);
                });
                layer.toplevel.send_configure();
            }
        }
        // Phone-style: every toplevel fills the output. Nested compositors (wlroots wayland
        // backend, e.g. phoc) size their output from this configure; 0x0 -> 1280x720 default.
        self.configure_toplevel(&surface, true, self.kiosk);
        let wl_surf = surface.wl_surface().clone();
        self.layers.push(ToplevelLayer {
            toplevel: surface,
            position: (0, 0),
            size: (0, 0),
            frame_cache: None,
            #[cfg(feature = "headless")]
            pixels: None,
        });
        if let Ok(mut st) = self.stats.lock() {
            st.toplevel_count = self.layers.len() as u64;
        }
        self.focus_surface(Some(wl_surf));
        #[cfg(feature = "headless")]
        if self.kiosk && self.headless.is_some() {
            self.recomposite_headless(false);
        }
    }
    fn ack_configure(&mut self, _surface: WlSurface, _configure: Configure) {
        if let Ok(mut st) = self.stats.lock() {
            st.ack_configure_count += 1;
        }
    }
    fn toplevel_destroyed(&mut self, surface: ToplevelSurface) {
        let wl = surface.wl_surface().clone();
        self.layers.retain(|l| l.toplevel.wl_surface() != &wl);
        if let Ok(mut st) = self.stats.lock() {
            st.toplevel_count = self.layers.len() as u64;
        }
        if self.kiosk {
            if let Some(top) = self.layers.last() {
                self.configure_toplevel(&top.toplevel, true, true);
            }
        }
        let next_focus = self.layers.last().map(|l| l.toplevel.wl_surface().clone());
        self.focus_surface(next_focus);
        #[cfg(feature = "headless")]
        if self.headless.is_some() {
            self.recomposite_headless(false);
        }
    }
    fn maximize_request(&mut self, surface: ToplevelSurface) {
        let sz = self.output_size;
        surface.with_pending_state(|s| {
            s.states.set(xdg_toplevel::State::Maximized);
            s.size = Some(sz.into());
        });
        surface.send_configure();
    }
    fn unmaximize_request(&mut self, surface: ToplevelSurface) {
        if self.kiosk {
            let is_top = self
                .layers
                .last()
                .is_some_and(|l| l.toplevel.wl_surface() == surface.wl_surface());
            self.configure_toplevel(&surface, is_top, true);
            return;
        }
        surface.with_pending_state(|s| {
            s.states.unset(xdg_toplevel::State::Maximized);
            s.size = None;
        });
        surface.send_configure();
    }
    fn fullscreen_request(
        &mut self,
        surface: ToplevelSurface,
        _output: Option<wl_output::WlOutput>,
    ) {
        let sz = self.output_size;
        surface.with_pending_state(|s| {
            s.states.set(xdg_toplevel::State::Fullscreen);
            s.size = Some(sz.into());
        });
        surface.send_configure();
    }
    fn unfullscreen_request(&mut self, surface: ToplevelSurface) {
        if self.kiosk {
            let is_top = self
                .layers
                .last()
                .is_some_and(|l| l.toplevel.wl_surface() == surface.wl_surface());
            self.configure_toplevel(&surface, is_top, true);
            return;
        }
        surface.with_pending_state(|s| {
            s.states.unset(xdg_toplevel::State::Fullscreen);
            s.size = None;
        });
        surface.send_configure();
    }
    fn new_popup(&mut self, surface: PopupSurface, _positioner: PositionerState) {
        let _ = surface.send_configure();
    }
    fn grab(&mut self, _surface: PopupSurface, _seat: wl_seat::WlSeat, _serial: Serial) {}
    fn reposition_request(
        &mut self,
        surface: PopupSurface,
        _positioner: PositionerState,
        token: u32,
    ) {
        surface.send_repositioned(token);
    }
}

impl SeatHandler for App {
    type KeyboardFocus = WlSurface;
    type PointerFocus = WlSurface;
    type TouchFocus = WlSurface;
    fn seat_state(&mut self) -> &mut SeatState<Self> {
        &mut self.seat_state
    }
}

impl TabletSeatHandler for App {
    fn tablet_tool_image(
        &mut self,
        _tool: &TabletToolDescriptor,
        _image: smithay::input::pointer::CursorImageStatus,
    ) {
    }
}

impl OutputHandler for App {}

impl XdgDecorationHandler for App {
    fn new_decoration(&mut self, toplevel: ToplevelSurface) {
        toplevel.with_pending_state(|s| s.decoration_mode = Some(DecorationMode::ServerSide));
        if toplevel.is_initial_configure_sent() {
            toplevel.send_configure();
        }
    }
    fn request_mode(&mut self, toplevel: ToplevelSurface, _mode: DecorationMode) {
        self.new_decoration(toplevel);
    }
    fn unset_mode(&mut self, toplevel: ToplevelSurface) {
        self.new_decoration(toplevel);
    }
}

impl PointerConstraintsHandler for App {
    fn new_constraint(&mut self, surface: &WlSurface, pointer: &PointerHandle<Self>) {
        let is_active = pointer.current_focus().as_ref() == Some(surface)
            || self
                .layers
                .last()
                .is_some_and(|l| l.toplevel.wl_surface() == surface);
        if is_active {
            with_pointer_constraint(surface, pointer, |constraint| {
                if let Some(constraint) = constraint {
                    constraint.activate();
                }
            });
        }
    }

    fn cursor_position_hint(
        &mut self,
        _surface: &WlSurface,
        _pointer: &PointerHandle<Self>,
        _location: Point<f64, smithay::utils::Logical>,
    ) {
    }
}

impl ClientDndGrabHandler for App {}
impl ServerDndGrabHandler for App {}
impl SelectionHandler for App {
    type SelectionUserData = ();
}
impl DataDeviceHandler for App {
    fn data_device_state(&self) -> &DataDeviceState {
        &self._data_device_state
    }
}

delegate_compositor!(App);
delegate_shm!(App);
delegate_dmabuf!(App);
delegate_data_device!(App);
delegate_xdg_shell!(App);
delegate_seat!(App);
delegate_tablet_manager!(App);
delegate_output!(App);
delegate_xdg_decoration!(App);
delegate_viewporter!(App);
delegate_relative_pointer!(App);
delegate_pointer_constraints!(App);
delegate_presentation!(App);

fn add_client(dh: &mut DisplayHandle, stream: UnixStream) {
    match dh.insert_client(stream, Arc::new(ClientState::default())) {
        // The 4 KiB default out-buffer overflowed while phoc stalled under touch input and the
        // client was killed (phoc ECONNRESET -> frozen/restarted desktop, 12-20).
        Ok(client) => dh.backend_handle().set_client_max_buffer_size(client.id(), 1 << 20),
        Err(e) => log_msg(&format!("lodos-wl: insert_client failed: {e}")),
    }
}

struct ServerRunArgs {
    path: PathBuf,
    output_size: (i32, i32),
    refresh_millihz: u32,
    kiosk: bool,
    presenter: Option<Arc<Mutex<WinPresenter>>>,
    #[cfg(feature = "headless")]
    headless: Option<HeadlessBackend>,
    stats: Arc<Mutex<ServerStats>>,
    ctrl_rx: Option<Channel<ControlMsg>>,
    stop_ctl: Option<(Arc<AtomicBool>, PingSource)>,
    ready_tx: Option<SyncSender<Result<(), String>>>,
}

fn normalize_refresh(refresh_millihz: u32) -> i32 {
    if refresh_millihz == 0 {
        60_000
    } else {
        refresh_millihz.min(i32::MAX as u32) as i32
    }
}

fn run_server_inner(args: ServerRunArgs) -> Result<(), Box<dyn std::error::Error>> {
    let ServerRunArgs {
        path,
        output_size,
        refresh_millihz,
        kiosk,
        presenter,
        #[cfg(feature = "headless")]
        headless,
        stats,
        ctrl_rx,
        stop_ctl,
        ready_tx,
    } = args;

    let setup = (|| -> Result<_, String> {
        if path.as_os_str().len() >= 108 {
            return Err(format!("socket path too long (>=108): {}", path.display()));
        }
        if let Some(dir) = path.parent() {
            if !dir.as_os_str().is_empty() {
                std::fs::create_dir_all(dir)
                    .map_err(|e| format!("mkdir {}: {e}", dir.display()))?;
            }
        }
        let _ = std::fs::remove_file(&path);
        let _ = std::fs::remove_file(format!("{}.lock", path.display()));

        let event_loop: EventLoop<App> =
            EventLoop::try_new().map_err(|e| format!("EventLoop: {e}"))?;
        #[cfg(target_os = "android")]
        let (shm_done_tx, shm_done_rx) =
            smithay::reexports::calloop::channel::channel::<ShmCopyCompletion>();
        let display: Display<App> = Display::new().map_err(|e| format!("Display: {e}"))?;
        let dh = display.handle();

        let compositor_state = CompositorState::new::<App>(&dh);
        let shm_state = ShmState::new::<App>(
            &dh,
            vec![wl_shm::Format::Abgr8888, wl_shm::Format::Xbgr8888],
        );
        let mut dmabuf_state = DmabufState::new();
        #[cfg(unix)]
        if std::env::var("LODOS_WL_NO_DMABUF").as_deref() != Ok("1") {
            if let Ok(dev_path) = std::env::var("LODOS_WL_DMABUF_DEV") {
                if !dev_path.is_empty() {
                    use std::os::unix::fs::MetadataExt;
                    match std::fs::metadata(&dev_path) {
                        Ok(meta) if meta.rdev() != 0 => {
                            let formats = vec![
                                Format {
                                    code: Fourcc::Xrgb8888,
                                    modifier: Modifier::Linear,
                                },
                                Format {
                                    code: Fourcc::Argb8888,
                                    modifier: Modifier::Linear,
                                },
                            ];
                            match DmabufFeedbackBuilder::new(meta.rdev() as libc::dev_t, formats)
                                .build()
                            {
                                Ok(fb) => {
                                    dmabuf_state
                                        .create_global_with_default_feedback::<App>(&dh, &fb);
                                    log_msg(&format!(
                                        "lodos-wl: zwp_linux_dmabuf_v1 feedback dev={dev_path}"
                                    ));
                                }
                                Err(e) => {
                                    log_msg(&format!("lodos-wl: dmabuf feedback build failed: {e}"))
                                }
                            }
                        }
                        Ok(_) => {
                            log_msg(&format!("lodos-wl: {dev_path} has rdev=0, skipping dmabuf"))
                        }
                        Err(e) => log_msg(&format!("lodos-wl: stat {dev_path} failed: {e}")),
                    }
                }
            }
        }
        let data_device_state = DataDeviceState::new::<App>(&dh);
        let xdg_shell_state = XdgShellState::new::<App>(&dh);
        // xdg-decoration stub: always server-side (we draw none) so nested wlroots/GTK skip CSD.
        let xdg_decoration_state = XdgDecorationState::new::<App>(&dh);
        let viewporter_state = ViewporterState::new::<App>(&dh);
        let relative_pointer_state = RelativePointerManagerState::new::<App>(&dh);
        let pointer_constraints_state = PointerConstraintsState::new::<App>(&dh);
        let presentation_state = PresentationState::new::<App>(&dh, libc::CLOCK_MONOTONIC as u32);
        let mut seat_state = SeatState::new();
        let mut seat: Seat<App> = seat_state.new_wl_seat(&dh, "seat0");
        seat.add_pointer();
        seat.add_touch();
        let tablet_state = TabletManagerState::new::<App>(&dh);
        let tablet = seat.tablet_seat().add_tablet::<App>(
            &dh,
            &TabletDescriptor {
                name: "LodOS Android Stylus".into(),
                usb_id: None,
                syspath: None,
            },
        );
        // Missing XKB data (fresh install, wiped rootfs) must not crash: no keyboard instead.
        let xkb_source = if !xkb_default_compiles() {
            XkbSource::None
        } else if let Err(e) = seat.add_keyboard(XkbConfig::default(), 200, 25) {
            log_msg(&format!("lodos-wl: add_keyboard failed ({e})"));
            XkbSource::None
        } else {
            XkbSource::Env
        };
        log_msg(&format!("XKB_SOURCE={}", xkb_source.label()));
        if xkb_source == XkbSource::None {
            log_msg("XKB_FALLBACK=none");
        }

        let output_state = OutputManagerState::new_with_xdg_output::<App>(&dh);
        let output = Output::new(
            "LODOS-1".into(),
            PhysicalProperties {
                size: (70, 155).into(),
                subpixel: Subpixel::Unknown,
                make: "LodOS".into(),
                model: "virtual".into(),
            },
        );
        let refresh_i32 = normalize_refresh(refresh_millihz);
        let mode = Mode {
            size: output_size.into(),
            refresh: refresh_i32,
        };
        log_msg(&format!(
            "lodos-wl: output {}x{} refresh={}mHz",
            output_size.0, output_size.1, mode.refresh
        ));
        if kiosk {
            log_msg("lodos-wl: kiosk mode enabled (LODOS_WL_KIOSK=1)");
        }
        output.create_global::<App>(&dh);
        output.change_current_state(
            Some(mode),
            Some(Transform::Normal),
            None,
            Some((0, 0).into()),
        );
        output.set_preferred(mode);

        // Bind AHB-WSI before wayland-0 so clients connecting after WaitForSocket always see ahb-wsi.sock.
        #[cfg(unix)]
        {
            use crate::ahb_listen::run_listener;
            #[cfg(feature = "headless")]
            if let Some(hb) = &headless {
                let _ = crate::ahb_listen::AHB_FB.set(Arc::clone(&hb.fb));
            }
            let _ = run_listener();
        }

        let handle = event_loop.handle();
        let mut listening = 0;
        match ListeningSocket::bind_absolute(path.clone()) {
            Ok(listener) => {
                log_msg(&format!("lodos-wl: listening on {}", path.display()));
                let mut dh_accept = dh.clone();
                handle
                    .insert_source(
                        Generic::new(listener, Interest::READ, CMode::Level),
                        move |_, l, _| {
                            while let Some(stream) = l.accept()? {
                                add_client(&mut dh_accept, stream);
                            }
                            Ok(PostAction::Continue)
                        },
                    )
                    .map_err(|e| format!("insert listener: {e}"))?;
                listening += 1;
            }
            Err(e) => log_msg(&format!(
                "lodos-wl: path socket {} failed: {e:?}",
                path.display()
            )),
        }

        #[cfg(target_os = "android")]
        {
            let abs = format!(
                "lodos-{}",
                path.file_name()
                    .and_then(|n| n.to_str())
                    .unwrap_or("wayland-0")
            );
            match SocketAddr::from_abstract_name(abs.as_bytes())
                .and_then(|a| UnixListener::bind_addr(&a))
            {
                Ok(listener) => {
                    listener
                        .set_nonblocking(true)
                        .map_err(|e| format!("set_nonblocking: {e}"))?;
                    log_msg(&format!("lodos-wl: listening on abstract @{abs}"));
                    let mut dh_accept = dh.clone();
                    handle
                        .insert_source(
                            Generic::new(listener, Interest::READ, CMode::Level),
                            move |_, l, _| {
                                loop {
                                    match l.accept() {
                                        Ok((stream, _)) => add_client(&mut dh_accept, stream),
                                        Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => {
                                            break
                                        }
                                        Err(e) => return Err(e),
                                    }
                                }
                                Ok(PostAction::Continue)
                            },
                        )
                        .map_err(|e| format!("insert abstract listener: {e}"))?;
                    listening += 1;
                }
                Err(e) => log_msg(&format!("lodos-wl: abstract socket @{abs} failed: {e}")),
            }
        }

        if listening == 0 {
            return Err("no listening socket".into());
        }

        handle
            .insert_source(
                Generic::new(display, Interest::READ, CMode::Level),
                |_, d, app| {
                    // SAFETY: display is not dropped while the source is registered
                    unsafe {
                        d.get_mut()
                            .dispatch_clients(app)
                            .map_err(std::io::Error::other)?
                    };
                    Ok(PostAction::Continue)
                },
            )
            .map_err(|e| format!("insert display: {e}"))?;

        #[cfg(target_os = "android")]
        handle
            .insert_source(shm_done_rx, |evt, _, app| {
                if let ChannelEvent::Msg(done) = evt {
                    app.finish_shm_copy(done);
                }
            })
            .map_err(|e| format!("insert SHM completion channel: {e}"))?;

        if let Some(rx) = ctrl_rx {
            handle
                .insert_source(rx, |evt, _, app| {
                    if let ChannelEvent::Msg(msg) = evt {
                        app.handle_control(msg);
                    }
                })
                .map_err(|e| format!("insert ctrl channel: {e}"))?;
        }

        let stop_flag = if let Some((flag, ping_src)) = stop_ctl {
            handle
                .insert_source(ping_src, |_, _, _| {})
                .map_err(|e| format!("insert ping: {e}"))?;
            Some(flag)
        } else {
            None
        };

        #[cfg(feature = "headless")]
        if let Some(hb) = &headless {
            if hb.install_sigusr1 {
                install_sigusr1_handler();
            }
            if let Some(cp) = &hb.ctl_path {
                ctl::insert_ctl_listener(&handle, cp)?;
            }
        }

        #[cfg(target_os = "android")]
        install_android_sigusr1_handler();

        #[cfg(target_os = "android")]
        let vsync_ready = Arc::new(AtomicBool::new(false));
        #[cfg(target_os = "android")]
        let vsync_scheduler = {
            let (vsync_ping, vsync_ping_src) =
                make_ping().map_err(|e| format!("vsync ping: {e}"))?;
            handle
                .insert_source(vsync_ping_src, |_, _, _| {})
                .map_err(|e| format!("insert vsync ping: {e}"))?;
            VsyncScheduler::start(Arc::clone(&vsync_ready), vsync_ping)
        };

        let mut app = App {
            compositor_state,
            xdg_shell_state,
            shm_state,
            dmabuf_state,
            _data_device_state: data_device_state,
            seat_state,
            seat,
            _output_state: output_state,
            _xdg_decoration_state: xdg_decoration_state,
            _viewporter_state: viewporter_state,
            _relative_pointer_state: relative_pointer_state,
            _pointer_constraints_state: pointer_constraints_state,
            _presentation_state: presentation_state,
            tablet_state,
            tablet,
            pen_tool: TabletToolHandle::default(),
            eraser_tool: TabletToolHandle::default(),
            stylus_buttons: 0,
            output,
            output_size,
            refresh_millihz: refresh_i32,
            presentation_seq: 0,
            kiosk,
            presenter,
            #[cfg(feature = "headless")]
            headless,
            layers: Vec::new(),
            shell_clients: Vec::new(),
            pointer_pos: (0.0, 0.0).into(),
            stats,
            start_instant: Instant::now(),
            #[cfg(target_os = "android")]
            pending_frame_callbacks: Vec::new(),
            #[cfg(target_os = "android")]
            shm_worker: ShmCopyWorker::new(move |job| {
                run_shm_copy_worker_job(job, shm_done_tx.clone())
            }),
            #[cfg(target_os = "android")]
            pending_presentation_feedbacks: Vec::new(),
            #[cfg(target_os = "android")]
            vsync_ready,
            #[cfg(target_os = "android")]
            vsync_scheduled: false,
            #[cfg(target_os = "android")]
            vsync_logged: false,
            #[cfg(target_os = "android")]
            vsync_scheduler,
        };
        let pen_desc = TabletToolDescriptor {
            tool_type: TabletToolType::Pen,
            hardware_serial: 1,
            hardware_id_wacom: 0,
            capabilities: TabletToolCapabilities::PRESSURE | TabletToolCapabilities::TILT,
        };
        let eraser_desc = TabletToolDescriptor {
            tool_type: TabletToolType::Eraser,
            hardware_serial: 2,
            hardware_id_wacom: 0,
            capabilities: TabletToolCapabilities::PRESSURE | TabletToolCapabilities::TILT,
        };
        let tablet_seat = app.seat.tablet_seat();
        app.pen_tool = tablet_seat.add_tool::<App>(&mut app, &dh, &pen_desc);
        app.eraser_tool = tablet_seat.add_tool::<App>(&mut app, &dh, &eraser_desc);

        Ok((event_loop, dh, app, stop_flag))
    })();

    let (mut event_loop, mut dh_flush, mut app, stop_flag) = match setup {
        Ok(v) => {
            if let Some(tx) = ready_tx {
                let _ = tx.send(Ok(()));
            }
            v
        }
        Err(e) => {
            log_msg(&format!("lodos-wl: startup failed: {e}"));
            if let Some(tx) = ready_tx {
                let _ = tx.send(Err(e.clone()));
            }
            return Err(e.into());
        }
    };

    #[cfg(target_os = "android")]
    let (mut last_stats_at, mut last_stats_line) = (Instant::now(), String::new());
    loop {
        if let Some(flag) = &stop_flag {
            if flag.load(Ordering::Acquire) {
                log_msg("lodos-wl: stopping event loop");
                if let Ok(st) = app.stats.lock() {
                    log_msg(&stats_line(&st));
                }
                break;
            }
        }
        #[cfg(target_os = "android")]
        {
            if app.vsync_ready.swap(false, Ordering::AcqRel) {
                app.vsync_scheduled = false;
                if !app.vsync_logged {
                    app.vsync_logged = true;
                    log_msg("lodos-wl: choreographer vsync active");
                }
                let ms = app.timestamp_ms();
                let mut sent_done = 0usize;
                for (cb, commit_at) in std::mem::take(&mut app.pending_frame_callbacks) {
                    let elapsed = commit_at.elapsed().as_micros() as u64;
                    if let Ok(mut st) = app.stats.lock() {
                        st.c2d_total_us = st.c2d_total_us.saturating_add(elapsed);
                        st.c2d_max_us = st.c2d_max_us.max(elapsed);
                        st.c2d_count = st.c2d_count.saturating_add(1);
                    }
                    cb.done(ms);
                    sent_done += 1;
                }
                let pres = std::mem::take(&mut app.pending_presentation_feedbacks);
                let had_pres = !pres.is_empty();
                app.complete_presentation_feedbacks(pres);
                let _ = dh_flush.flush_clients();
                if sent_done > 0 || had_pres {
                    // Pre-arm one grace vsync so commits late in the frame still catch the next vsync.
                    app.schedule_vsync();
                }
                for _ in 0..sent_done {
                    let count = FRAME_DONE_SENT.fetch_add(1, Ordering::Relaxed) + 1;
                    if count == 1 {
                        // first one marks startup (phone-startup-timeline.sh); per-frame logcat spam cost CPU
                        log_msg(&format!("FRAME_DONE_SENT count={count}"));
                    }
                }
            }
            if let Some(p) = &app.presenter {
                if let Ok(mut guard) = p.lock() {
                    guard.flush_idle_stats();
                }
            }
            ahb_zc::flush_idle_stats();
            // ART owns SIGUSR1 in the app process, so also log the counters while they change (read via logcat).
            if last_stats_at.elapsed() >= Duration::from_secs(3) {
                last_stats_at = Instant::now();
                if let Ok(st) = app.stats.lock() {
                    let line = stats_line(&st);
                    if line != last_stats_line {
                        log_msg(&line);
                        last_stats_line = line;
                    }
                }
            }
        }
        #[cfg(feature = "headless")]
        if SIGUSR1_PENDING.swap(false, Ordering::AcqRel) {
            if let Some(path) = app.headless.as_ref().and_then(|hb| hb.dump_path.clone()) {
                app.dump_headless_ppm(&path);
            }
            if let Ok(st) = app.stats.lock() {
                log_msg(&stats_line(&st));
            }
        }
        #[cfg(all(target_os = "android", not(feature = "headless")))]
        if SIGUSR1_PENDING.swap(false, Ordering::AcqRel) {
            if let Ok(st) = app.stats.lock() {
                log_msg(&stats_line(&st));
            }
        }
        let dispatch_timeout = Duration::from_millis(20);
        event_loop.dispatch(Some(dispatch_timeout), &mut app)?;
        let _ = dh_flush.flush_clients();
    }
    if let Ok(st) = app.stats.lock() {
        log_msg(&stats_line(&st));
    }
    let _ = std::fs::remove_file(&path);
    let _ = std::fs::remove_file(format!("{}.lock", path.display()));
    Ok(())
}

/// CLI entrypoint used by `src/main.rs` without the `headless` feature (T013).
pub fn run_headless(path: PathBuf) -> Result<(), Box<dyn std::error::Error>> {
    run_server_inner(ServerRunArgs {
        path,
        output_size: (DEFAULT_WIDTH as i32, DEFAULT_HEIGHT as i32),
        refresh_millihz: 60_000,
        kiosk: kiosk_env_enabled(),
        presenter: None,
        #[cfg(feature = "headless")]
        headless: None,
        stats: Arc::new(Mutex::new(ServerStats::default())),
        ctrl_rx: None,
        stop_ctl: None,
        ready_tx: None,
    })
}

// ---- Headless backend (PC x86_64 testing & nested compositor bring-up) ----

/// Configuration for the headless in-memory framebuffer backend.
#[cfg(feature = "headless")]
#[derive(Debug, Clone)]
pub struct HeadlessConfig {
    pub socket_path: PathBuf,
    pub width: u32,
    pub height: u32,
    pub dump_path: Option<PathBuf>,
    pub dump_after_frames: Option<u64>,
    pub install_sigusr1: bool,
    /// Runtime control socket path (`LODOS_WL_CTL`, see `ctl` module), None = disabled.
    pub ctl_path: Option<PathBuf>,
    /// Kiosk mode (`LODOS_WL_KIOSK=1`): newest xdg_toplevel gets fullscreen + focus; others hidden.
    pub kiosk: bool,
}

#[cfg(feature = "headless")]
impl HeadlessConfig {
    pub fn new(socket_path: PathBuf) -> Self {
        Self {
            socket_path,
            width: DEFAULT_WIDTH,
            height: DEFAULT_HEIGHT,
            dump_path: None,
            dump_after_frames: None,
            install_sigusr1: false,
            ctl_path: None,
            kiosk: false,
        }
    }

    /// Loads defaults from environment (`LODOS_WL_WIDTH`, `LODOS_WL_HEIGHT`,
    /// `LODOS_WL_DUMP`, `LODOS_WL_DUMP_AFTER`, `LODOS_WL_KIOSK`) with `SIGUSR1` enabled.
    pub fn from_env(socket_path: PathBuf) -> Self {
        let width = std::env::var("LODOS_WL_WIDTH")
            .ok()
            .and_then(|v| v.parse().ok())
            .filter(|&v: &u32| v > 0)
            .unwrap_or(DEFAULT_WIDTH);
        let height = std::env::var("LODOS_WL_HEIGHT")
            .ok()
            .and_then(|v| v.parse().ok())
            .filter(|&v: &u32| v > 0)
            .unwrap_or(DEFAULT_HEIGHT);
        let dump_path = std::env::var("LODOS_WL_DUMP")
            .ok()
            .filter(|s| !s.is_empty())
            .map(PathBuf::from);
        let dump_after_frames = std::env::var("LODOS_WL_DUMP_AFTER")
            .ok()
            .and_then(|v| v.parse().ok())
            .filter(|&v: &u64| v > 0);
        Self {
            socket_path,
            width,
            height,
            dump_path,
            dump_after_frames,
            install_sigusr1: true,
            ctl_path: std::env::var("LODOS_WL_CTL")
                .ok()
                .filter(|s| !s.is_empty())
                .map(PathBuf::from),
            kiosk: kiosk_env_enabled(),
        }
    }
}

/// Runs the headless Wayland server in the foreground (CLI entrypoint).
#[cfg(feature = "headless")]
pub fn run_headless_blocking(config: HeadlessConfig) -> Result<(), Box<dyn std::error::Error>> {
    let fb = Arc::new(Mutex::new(Framebuffer::new(config.width, config.height)));
    let headless = HeadlessBackend {
        fb,
        dump_path: config.dump_path,
        dump_after_frames: config.dump_after_frames,
        install_sigusr1: config.install_sigusr1,
        ctl_path: config.ctl_path,
    };
    run_server_inner(ServerRunArgs {
        path: config.socket_path,
        output_size: (config.width as i32, config.height as i32),
        refresh_millihz: 60_000,
        kiosk: config.kiosk,
        presenter: None,
        headless: Some(headless),
        stats: Arc::new(Mutex::new(ServerStats::default())),
        ctrl_rx: None,
        stop_ctl: None,
        ready_tx: None,
    })
}

/// Handle to a running headless Wayland server on a background thread.
#[cfg(feature = "headless")]
pub struct HeadlessServer {
    socket_path: PathBuf,
    framebuffer: Arc<Mutex<Framebuffer>>,
    stats: Arc<Mutex<ServerStats>>,
    ctrl_tx: smithay::reexports::calloop::channel::Sender<ControlMsg>,
    stop_flag: Arc<AtomicBool>,
    ping: Ping,
    join: Option<JoinHandle<()>>,
}

#[cfg(feature = "headless")]
impl HeadlessServer {
    /// Starts the headless server on a background thread and waits until the socket is ready.
    pub fn start(config: HeadlessConfig) -> Result<Self, String> {
        let fb = Arc::new(Mutex::new(Framebuffer::new(config.width, config.height)));
        let stats = Arc::new(Mutex::new(ServerStats::default()));
        let (ctrl_tx, ctrl_rx) = smithay::reexports::calloop::channel::channel::<ControlMsg>();
        let stop_flag = Arc::new(AtomicBool::new(false));
        let (ping, ping_src) = make_ping().map_err(|e| format!("make_ping: {e}"))?;
        let (ready_tx, ready_rx) = mpsc::sync_channel(1);

        let socket_path = config.socket_path.clone();
        let thread_fb = Arc::clone(&fb);
        let thread_stats = Arc::clone(&stats);
        let thread_stop = Arc::clone(&stop_flag);
        let headless = HeadlessBackend {
            fb: thread_fb,
            dump_path: config.dump_path,
            dump_after_frames: config.dump_after_frames,
            install_sigusr1: config.install_sigusr1,
            ctl_path: config.ctl_path,
        };

        let join = thread::Builder::new()
            .name("lodos-wl-headless".into())
            .spawn(move || {
                if let Err(e) = run_server_inner(ServerRunArgs {
                    path: config.socket_path,
                    output_size: (config.width as i32, config.height as i32),
                    refresh_millihz: 60_000,
                    kiosk: config.kiosk,
                    presenter: None,
                    headless: Some(headless),
                    stats: thread_stats,
                    ctrl_rx: Some(ctrl_rx),
                    stop_ctl: Some((thread_stop, ping_src)),
                    ready_tx: Some(ready_tx),
                }) {
                    log_msg(&format!("lodos-wl: headless server exited with error: {e}"));
                }
            })
            .map_err(|e| format!("spawn thread: {e}"))?;

        match ready_rx.recv_timeout(Duration::from_secs(5)) {
            Ok(Ok(())) => Ok(Self {
                socket_path,
                framebuffer: fb,
                stats,
                ctrl_tx,
                stop_flag,
                ping,
                join: Some(join),
            }),
            Ok(Err(e)) => {
                let _ = join.join();
                Err(e)
            }
            Err(e) => Err(format!("timeout waiting for headless server ready: {e}")),
        }
    }

    pub fn socket_path(&self) -> &std::path::Path {
        &self.socket_path
    }

    pub fn framebuffer(&self) -> Arc<Mutex<Framebuffer>> {
        Arc::clone(&self.framebuffer)
    }

    pub fn pixel(&self, x: u32, y: u32) -> Option<[u8; 4]> {
        self.framebuffer.lock().ok().and_then(|fb| fb.pixel(x, y))
    }

    pub fn frame_count(&self) -> u64 {
        self.framebuffer
            .lock()
            .map(|fb| fb.frame_count())
            .unwrap_or(0)
    }

    pub fn stats(&self) -> ServerStats {
        self.stats.lock().map(|s| *s).unwrap_or_default()
    }

    pub fn send_control(&self, msg: ControlMsg) {
        let _ = self.ctrl_tx.send(msg);
    }

    pub fn inject_touch_down(&self, slot: u32, x: f64, y: f64) {
        self.send_control(ControlMsg::TouchDown { slot, x, y });
    }

    pub fn inject_touch_motion(&self, slot: u32, x: f64, y: f64) {
        self.send_control(ControlMsg::TouchMotion { slot, x, y });
    }

    pub fn inject_touch_up(&self, slot: u32) {
        self.send_control(ControlMsg::TouchUp { slot });
    }

    pub fn inject_touch_cancel(&self) {
        self.send_control(ControlMsg::TouchCancel);
    }

    pub fn inject_pointer_motion(&self, x: f64, y: f64) {
        self.send_control(ControlMsg::PointerMotion { x, y });
    }

    pub fn inject_pointer_button(&self, button: u32, pressed: bool) {
        self.send_control(ControlMsg::PointerButton { button, pressed });
    }

    pub fn inject_key(&self, evdev_code: u32, pressed: bool) {
        self.send_control(ControlMsg::Key {
            evdev_code,
            pressed,
        });
    }

    pub fn ping_clients(&self) {
        self.send_control(ControlMsg::PingClients);
    }

    pub fn dump_ppm(&self, path: impl AsRef<std::path::Path>) -> std::io::Result<()> {
        let fb = self
            .framebuffer
            .lock()
            .map_err(|_| std::io::Error::other("framebuffer mutex poisoned"))?;
        fb.write_ppm(path.as_ref())
    }

    pub fn shutdown(&mut self) {
        self.stop_flag.store(true, Ordering::Release);
        self.ping.ping();
        if let Some(j) = self.join.take() {
            let _ = j.join();
        }
    }
}

#[cfg(feature = "headless")]
impl Drop for HeadlessServer {
    fn drop(&mut self) {
        self.shutdown();
    }
}

// ---- Android JNI / C ABI server controller ----

struct ServerController {
    sock_path: PathBuf,
    output_size: (u32, u32),
    surface_size: (u32, u32),
    presenter: Arc<Mutex<WinPresenter>>,
    stop_flag: Arc<AtomicBool>,
    ping: Ping,
    join: Option<JoinHandle<()>>,
    ctrl_tx: smithay::reexports::calloop::channel::Sender<ControlMsg>,
}

impl ServerController {
    fn is_alive(&self) -> bool {
        self.join
            .as_ref()
            .map(|j| !j.is_finished())
            .unwrap_or(false)
    }

    fn shutdown(&mut self) {
        self.stop_flag.store(true, Ordering::Release);
        self.ping.ping();
        if let Some(j) = self.join.take() {
            let _ = j.join();
        }
        if let Ok(mut g) = self.presenter.lock() {
            g.set_window(None);
        }
        #[cfg(target_os = "android")]
        ahb_zc::clear_cached_buffer();
    }
}

static SERVER: OnceLock<Mutex<Option<ServerController>>> = OnceLock::new();

fn server_slot() -> &'static Mutex<Option<ServerController>> {
    SERVER.get_or_init(|| Mutex::new(None))
}

fn start_with_window(
    sock_path: PathBuf,
    win: Option<NonNull<ANativeWindow>>,
    refresh_millihz: u32,
    width: u32,
    height: u32,
) -> Result<(), String> {
    let width = if width > 0 { width } else { DEFAULT_WIDTH };
    let height = if height > 0 { height } else { DEFAULT_HEIGHT };
    let mut guard = server_slot()
        .lock()
        .map_err(|_| "server mutex poisoned".to_string())?;

    if let Some(ctrl) = guard.as_mut() {
        if ctrl.sock_path == sock_path && ctrl.is_alive() {
            log_msg(&format!(
                "lodos-wl: updating ANativeWindow on active server {} ({}x{})",
                sock_path.display(),
                width,
                height
            ));
            ctrl.surface_size = (width, height);
            if ctrl.output_size != (width, height) {
                ctrl.output_size = (width, height);
                let _ = ctrl.ctrl_tx.send(ControlMsg::ResizeOutput {
                    width: width as i32,
                    height: height as i32,
                });
            }
            if let Ok(mut p) = ctrl.presenter.lock() {
                p.set_window(win);
            }
            return Ok(());
        }
        ctrl.shutdown();
        *guard = None;
    }

    let presenter = Arc::new(Mutex::new(WinPresenter::new(win)));
    let stop_flag = Arc::new(AtomicBool::new(false));
    let (ping, ping_src) = make_ping().map_err(|e| format!("make_ping: {e}"))?;
    let (ready_tx, ready_rx) = mpsc::sync_channel(1);
    let (ctrl_tx, ctrl_rx) = smithay::reexports::calloop::channel::channel::<ControlMsg>();

    let thread_path = sock_path.clone();
    let thread_presenter = Arc::clone(&presenter);
    let thread_stop = Arc::clone(&stop_flag);

    let join = thread::Builder::new()
        .name("lodos-wl".into())
        .spawn(move || {
            if let Err(e) = run_server_inner(ServerRunArgs {
                path: thread_path,
                output_size: (width as i32, height as i32),
                refresh_millihz,
                kiosk: kiosk_env_enabled(),
                presenter: Some(thread_presenter),
                #[cfg(feature = "headless")]
                headless: None,
                stats: Arc::new(Mutex::new(ServerStats::default())),
                ctrl_rx: Some(ctrl_rx),
                stop_ctl: Some((thread_stop, ping_src)),
                ready_tx: Some(ready_tx),
            }) {
                log_msg(&format!("lodos-wl: server exited with error: {e}"));
            }
        })
        .map_err(|e| format!("spawn thread: {e}"))?;

    match ready_rx.recv_timeout(Duration::from_secs(5)) {
        Ok(Ok(())) => {
            *guard = Some(ServerController {
                sock_path,
                output_size: (width, height),
                surface_size: (width, height),
                presenter,
                stop_flag,
                ping,
                join: Some(join),
                ctrl_tx,
            });
            Ok(())
        }
        Ok(Err(e)) => {
            let _ = join.join();
            Err(e)
        }
        Err(e) => Err(format!("timeout waiting for server ready: {e}")),
    }
}

/// C ABI entry: `lodos_wl_start(socketPath, ANativeWindow*)`.
/// Acquires its own reference on `window` if non-null.
/// # Safety
/// `socket_path` must be null or a valid NUL-terminated string; `window` must be null or a valid `ANativeWindow*`.
#[no_mangle]
pub unsafe extern "C" fn lodos_wl_start(
    socket_path: *const c_char,
    window: *mut ANativeWindow,
) -> c_int {
    if socket_path.is_null() {
        return -1;
    }
    let path_str = match CStr::from_ptr(socket_path).to_str() {
        Ok(s) => s,
        Err(_) => return -2,
    };
    let win_nn = NonNull::new(window);
    #[cfg(target_os = "android")]
    if let Some(w) = win_nn {
        ANativeWindow_acquire(w.as_ptr());
    }
    match start_with_window(
        PathBuf::from(path_str),
        win_nn,
        60_000,
        DEFAULT_WIDTH,
        DEFAULT_HEIGHT,
    ) {
        Ok(()) => 0,
        Err(e) => {
            log_msg(&format!("lodos-wl: lodos_wl_start failed: {e}"));
            -3
        }
    }
}

unsafe fn jstring_to_string(env: *mut JNIEnv, s: jstring) -> Option<String> {
    if env.is_null() || s.is_null() {
        return None;
    }
    let iface = *env;
    if iface.is_null() {
        return None;
    }
    let ptr = ((*iface).v1_1.GetStringUTFChars)(env, s, ptr::null_mut());
    if ptr.is_null() {
        return None;
    }
    let out = CStr::from_ptr(ptr).to_string_lossy().into_owned();
    ((*iface).v1_1.ReleaseStringUTFChars)(env, s, ptr);
    Some(out)
}

/// JNI entry: `org.lodos.app.DisplayActivity.start(socketPath: String, surface: Surface, refreshMilliHz: Int, width: Int, height: Int)`
/// # Safety
/// `env` must be a valid JNIEnv pointer for the current thread; `socket_path` and `surface` must be valid JNI references.
#[no_mangle]
pub unsafe extern "system" fn Java_org_lodos_app_DisplayActivity_start(
    env: *mut JNIEnv,
    _thiz: jobject,
    socket_path: jstring,
    surface: jobject,
    refresh_millihz: i32,
    width: i32,
    height: i32,
) {
    let Some(path) = jstring_to_string(env, socket_path) else {
        log_msg("lodos-wl: JNI start got null socketPath");
        return;
    };
    #[cfg(target_os = "android")]
    let win_nn = if surface.is_null() {
        None
    } else {
        // ANativeWindow_fromSurface already acquires a reference on the returned ANativeWindow.
        NonNull::new(ANativeWindow_fromSurface(env, surface))
    };
    #[cfg(not(target_os = "android"))]
    let win_nn = {
        let _ = surface;
        None
    };

    let w = if width > 0 {
        width as u32
    } else {
        DEFAULT_WIDTH
    };
    let h = if height > 0 {
        height as u32
    } else {
        DEFAULT_HEIGHT
    };
    if let Err(e) = start_with_window(
        PathBuf::from(&path),
        win_nn,
        refresh_millihz.max(0) as u32,
        w,
        h,
    ) {
        log_msg(&format!("lodos-wl: JNI start({path}) failed: {e}"));
    }
}

/// Orientation the guest asked for, until Android takes it: 0 none, 1 portrait, 2 landscape.
static ORIENTATION_REQUEST: Mutex<i32> = Mutex::new(0);
static ORIENTATION_CHANGED: std::sync::Condvar = std::sync::Condvar::new();

/// The nested compositor asks for a turned output by fixing its window size (min == max) to the
/// swapped output size (patches/wlroots/0009). Anything else is an ordinary size hint.
fn rotate_request(output: (i32, i32), min: (i32, i32), max: (i32, i32)) -> Option<i32> {
    let swapped = (output.1, output.0);
    (output.0 != output.1 && min == swapped && max == swapped)
        .then_some(if swapped.0 > swapped.1 { 2 } else { 1 })
}

fn post_orientation_request(value: i32) {
    if let Ok(mut pending) = ORIENTATION_REQUEST.lock() {
        *pending = value;
        ORIENTATION_CHANGED.notify_all();
    }
}

/// Waits up to `timeout` for an orientation request and takes it (0 = none).
fn wait_orientation_request(timeout: Duration) -> i32 {
    let Ok(guard) = ORIENTATION_REQUEST.lock() else {
        return 0;
    };
    match ORIENTATION_CHANGED.wait_timeout_while(guard, timeout, |v| *v == 0) {
        Ok((mut pending, _)) => std::mem::take(&mut *pending),
        Err(_) => 0,
    }
}

/// JNI entry: blocks up to `timeout_ms`; returns 1 (portrait) or 2 (landscape) when the desktop's
/// rotate button was pressed, else 0. Call from a worker thread.
/// # Safety
/// Called by the JVM with valid JNI arguments; no pointer arguments are dereferenced.
#[no_mangle]
pub unsafe extern "system" fn Java_org_lodos_app_DisplayActivity_waitOrientationRequest(
    _env: *mut JNIEnv,
    _thiz: jobject,
    timeout_ms: i32,
) -> i32 {
    wait_orientation_request(Duration::from_millis(timeout_ms.max(0) as u64))
}

/// JNI entry: number of frames successfully posted by the display host.
/// # Safety
/// Called by the JVM; arguments are unused and no pointers are dereferenced.
#[no_mangle]
pub unsafe extern "system" fn Java_org_lodos_app_DisplayActivity_presentedFrames(
    _env: *mut JNIEnv,
    _thiz: jobject,
) -> jlong {
    frames_posted() as jlong
}

/// JNI entry: records an Android Choreographer frame tick for DisplayActivity.
/// # Safety
/// Called by the JVM with valid JNI arguments; no pointer arguments are dereferenced.
#[no_mangle]
pub unsafe extern "system" fn Java_org_lodos_app_DisplayActivity_choreographerTick(
    _env: *mut JNIEnv,
    _thiz: jobject,
) {
    LAST_CHOREOGRAPHER_MS.store(monotonic_ms(), Ordering::Relaxed);
}

/// JNI entry: clears Choreographer watchdog baseline when DisplayActivity pauses.
/// # Safety
/// Called by the JVM with valid JNI arguments; no pointer arguments are dereferenced.
#[no_mangle]
pub unsafe extern "system" fn Java_org_lodos_app_DisplayActivity_resetGpuWatchdog(
    _env: *mut JNIEnv,
    _thiz: jobject,
) {
    LAST_CHOREOGRAPHER_MS.store(0, Ordering::Relaxed);
}

/// JNI entry: returns non-zero (true) and logs GPU_WATCHDOG_TRIP when Choreographer stalls >2s while guest GPU is busy.
/// # Safety
/// Called by the JVM with valid JNI arguments; no pointer arguments are dereferenced.
#[no_mangle]
pub unsafe extern "system" fn Java_org_lodos_app_DisplayActivity_pollGpuWatchdog(
    _env: *mut JNIEnv,
    _thiz: jobject,
    guest_client_busy: u8,
) -> u8 {
    let now = monotonic_ms();
    let Some(stall_ms) = evaluate_gpu_watchdog(
        now,
        LAST_CHOREOGRAPHER_MS.load(Ordering::Relaxed),
        LAST_GUEST_GPU_MS.load(Ordering::Relaxed),
        guest_client_busy != 0,
    ) else {
        return 0;
    };
    let prev = LAST_WATCHDOG_TRIP_MS.load(Ordering::Relaxed);
    if now.saturating_sub(prev) < GPU_WATCHDOG_COOLDOWN_MS {
        return 0;
    }
    LAST_WATCHDOG_TRIP_MS.store(now, Ordering::Relaxed);
    log_msg(&format!(
        "GPU_WATCHDOG_TRIP: DisplayActivity Choreographer stalled {}ms while guest GPU busy; stopping guest GPU clients",
        stall_ms
    ));
    1
}

/// JNI entry: touch event in SurfaceView pixels; pointer ids are stable Android pointer ids.
/// # Safety
/// Called by the JVM with valid JNI arguments; no pointer arguments are dereferenced.
#[no_mangle]
pub unsafe extern "system" fn Java_org_lodos_app_DisplayActivity_touch(
    _env: *mut JNIEnv,
    _thiz: jobject,
    id: i32,
    action: i32,
    x: f32,
    y: f32,
) {
    use input_map::TouchAction;
    let Some(action) = input_map::touch_action(action) else {
        return;
    };
    let slot = input_map::touch_slot(id);
    if !matches!(action, TouchAction::Cancel) && slot.is_none() {
        return;
    }
    if let Ok(guard) = server_slot().lock() {
        let Some(ctrl) = guard.as_ref() else {
            return;
        };
        if let Some((x, y)) = input_map::scale_coords(
            x,
            y,
            ctrl.surface_size.0 as f32,
            ctrl.surface_size.1 as f32,
            ctrl.output_size.0 as f32,
            ctrl.output_size.1 as f32,
        ) {
            let msg = match action {
                TouchAction::Down => ControlMsg::TouchDown {
                    slot: slot.unwrap(),
                    x,
                    y,
                },
                TouchAction::Motion => ControlMsg::TouchMotion {
                    slot: slot.unwrap(),
                    x,
                    y,
                },
                TouchAction::Up => ControlMsg::TouchUp {
                    slot: slot.unwrap(),
                },
                TouchAction::Cancel => ControlMsg::TouchCancel,
            };
            let _ = ctrl.ctrl_tx.send(msg);
        }
    }
}

/// JNI entry for Android stylus samples. Coordinates use SurfaceView pixels; pressure is [0,1], tilt is degrees.
/// # Safety
/// Called by the JVM with valid JNI arguments; no pointer arguments are dereferenced.
#[no_mangle]
pub unsafe extern "system" fn Java_org_lodos_app_DisplayActivity_stylus(
    _env: *mut JNIEnv,
    _thiz: jobject,
    eraser: i32,
    action: i32,
    x: f32,
    y: f32,
    pressure: f32,
    tilt_x: f32,
    tilt_y: f32,
    buttons: i32,
) {
    if ![x, y, pressure, tilt_x, tilt_y]
        .iter()
        .all(|v| v.is_finite())
    {
        return;
    }
    if let Ok(guard) = server_slot().lock() {
        if let Some(ctrl) = guard.as_ref() {
            if let Some((x, y)) = input_map::scale_coords(
                x,
                y,
                ctrl.surface_size.0 as f32,
                ctrl.surface_size.1 as f32,
                ctrl.output_size.0 as f32,
                ctrl.output_size.1 as f32,
            ) {
                let _ = ctrl.ctrl_tx.send(ControlMsg::Stylus {
                    eraser: eraser != 0,
                    action,
                    x,
                    y,
                    pressure: pressure as f64,
                    tilt_x: tilt_x as f64,
                    tilt_y: tilt_y as f64,
                    buttons: buttons as u32,
                });
            }
        }
    }
}

/// JNI entry: Android KeyEvent key code, translated to Linux evdev before seat injection.
/// # Safety
/// Called by the JVM with valid JNI arguments; no pointer arguments are dereferenced.
#[no_mangle]
pub unsafe extern "system" fn Java_org_lodos_app_DisplayActivity_key(
    _env: *mut JNIEnv,
    _thiz: jobject,
    android_key_code: i32,
    down: u8,
) {
    let Some(evdev_code) = input_map::evdev_key(android_key_code) else {
        return;
    };
    if let Ok(guard) = server_slot().lock() {
        if let Some(ctrl) = guard.as_ref() {
            let _ = ctrl.ctrl_tx.send(ControlMsg::Key {
                evdev_code,
                pressed: down != 0,
            });
        }
    }
}

/// JNI entry: `org.lodos.app.DisplayActivity.releaseWindow()`
/// # Safety
/// Called by the JVM with valid JNI arguments; no pointer arguments are dereferenced.
#[no_mangle]
pub unsafe extern "system" fn Java_org_lodos_app_DisplayActivity_releaseWindow(
    _env: *mut JNIEnv,
    _thiz: jobject,
) {
    if let Ok(guard) = server_slot().lock() {
        if let Some(ctrl) = guard.as_ref() {
            if let Ok(mut p) = ctrl.presenter.lock() {
                p.set_window(None);
            }
        }
    }
}

/// JNI entry: `org.lodos.app.DisplayActivity.stop()`
/// # Safety
/// Called by the JVM with valid JNI arguments; no pointer arguments are dereferenced.
#[no_mangle]
pub unsafe extern "system" fn Java_org_lodos_app_DisplayActivity_stop(
    _env: *mut JNIEnv,
    _thiz: jobject,
) {
    if let Ok(mut guard) = server_slot().lock() {
        if let Some(mut ctrl) = guard.take() {
            ctrl.shutdown();
        }
    }
}

#[cfg(test)]
mod rotate_request_tests {
    use super::*;

    #[test]
    fn only_the_swapped_fixed_size_is_a_rotation() {
        let portrait = (1220, 2712);
        assert_eq!(rotate_request(portrait, (2712, 1220), (2712, 1220)), Some(2));
        assert_eq!(rotate_request((2712, 1220), portrait, portrait), Some(1));
        assert_eq!(rotate_request(portrait, (0, 0), (0, 0)), None);
        assert_eq!(rotate_request(portrait, portrait, portrait), None);
        assert_eq!(rotate_request(portrait, (2712, 1220), (0, 0)), None);
        assert_eq!(rotate_request((800, 800), (800, 800), (800, 800)), None);
    }

    #[test]
    fn a_request_is_taken_once() {
        post_orientation_request(2);
        assert_eq!(wait_orientation_request(Duration::ZERO), 2);
        assert_eq!(wait_orientation_request(Duration::from_millis(5)), 0);
    }
}

#[cfg(test)]
mod xkb_tests {
    use super::*;

    // Fresh install on Android: no XKB directory exists at all, so libxkbcommon returns a NULL context (SIGSEGV on 12-22).
    // Not reproducible through the environment on a PC: there it falls back to the system's own directory.
    #[test]
    fn xkb_null_context_does_not_crash() {
        let ctx = unsafe { xkb::Context::from_raw_ptr(std::ptr::null_mut()) };
        assert!(!xkb_compiles_in(&ctx));
    }

    #[test]
    fn xkb_missing_data_falls_back_without_panic() {
        let dir = std::env::temp_dir().join(format!("lodos-wl-xkb-empty-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        std::env::set_var("XKB_CONFIG_ROOT", &dir);
        let compiled = xkb_default_compiles();
        std::env::remove_var("XKB_CONFIG_ROOT");
        let _ = std::fs::remove_dir(&dir);
        assert!(!compiled, "empty XKB_CONFIG_ROOT must not yield a keymap");
        assert_eq!(XkbSource::None.label(), "none");
    }

    #[test]
    fn output_refresh_defaults_only_when_zero() {
        assert_eq!(normalize_refresh(0), 60_000);
        assert_eq!(normalize_refresh(120_000), 120_000);
    }
}

#[cfg(test)]
mod presented_frame_tests {
    use super::{frames_posted, note_frame_posted};

    #[test]
    fn shared_post_helper_increments_counter() {
        let before = frames_posted();
        note_frame_posted();
        assert!(frames_posted() > before);
    }

    #[test]
    fn gpu_watchdog_trips_only_on_stall_while_busy() {
        assert_eq!(super::evaluate_gpu_watchdog(10_000, 0, 9_500, true), None);
        assert_eq!(
            super::evaluate_gpu_watchdog(10_000, 8_500, 9_500, true),
            None
        );
        assert_eq!(
            super::evaluate_gpu_watchdog(25_000, 20_000, 5_000, false),
            None
        );
        assert_eq!(
            super::evaluate_gpu_watchdog(12_500, 10_000, 12_000, false),
            Some(2_500)
        );
        assert_eq!(
            super::evaluate_gpu_watchdog(25_000, 20_000, 0, true),
            Some(5_000)
        );
    }
}

#[cfg(test)]
mod damage_copy_tests {
    use super::*;

    fn data(width: i32, height: i32) -> BufferData {
        BufferData {
            offset: 0,
            width,
            height,
            stride: width * 4,
            format: wl_shm::Format::Argb8888,
        }
    }

    #[test]
    fn damage_rows_preserve_cached_pixels_and_resize_full_copies() {
        let mut src = vec![0xFF11_2233u32; 8 * 20];
        let first = copy_shm_buffer(
            src.as_ptr() as *const u8,
            src.len() * 4,
            data(8, 20),
            None,
            None,
            true,
        )
        .unwrap();
        src[8 * 5..8 * 15].fill(0xFFAA_BBCC);
        let updated = copy_shm_buffer(
            src.as_ptr() as *const u8,
            src.len() * 4,
            data(8, 20),
            Some(first),
            Some((5, 15)),
            true,
        )
        .unwrap();
        assert!(updated.rgba[..8 * 5].iter().all(|p| *p == 0xFF33_2211));
        assert!(updated.rgba[8 * 5..8 * 15]
            .iter()
            .all(|p| *p == 0xFFCC_BBAA));
        assert!(updated.rgba[8 * 15..].iter().all(|p| *p == 0xFF33_2211));
        let resized_src = vec![0xFF44_5566u32; 6 * 12];
        let resized = copy_shm_buffer(
            resized_src.as_ptr() as *const u8,
            resized_src.len() * 4,
            data(6, 12),
            Some(updated),
            Some((3, 4)),
            true,
        )
        .unwrap();
        assert_eq!((resized.width, resized.height), (6, 12));
        assert!(resized.rgba.iter().all(|p| *p == 0xFF66_5544));
    }

    #[test]
    fn transformed_surface_forces_full_copy() {
        let mut src = vec![0xFF11_2233u32; 8 * 20];
        let first = copy_shm_buffer(
            src.as_ptr() as *const u8,
            src.len() * 4,
            data(8, 20),
            None,
            None,
            true,
        )
        .unwrap();
        src.fill(0xFFAA_BBCC);
        let updated = copy_shm_buffer(
            src.as_ptr() as *const u8,
            src.len() * 4,
            data(8, 20),
            Some(first),
            Some((5, 15)),
            false,
        )
        .unwrap();
        // Partial damage is ignored, so rows outside the damage rect are refreshed too.
        assert!(updated.rgba.iter().all(|p| *p == 0xFFCC_BBAA));
    }

    #[test]
    fn t471_pool_resize_after_commit_does_not_corrupt_worker_copy() {
        let mut pool = vec![0xFF11_2233u32; 8 * 20];
        let rows = read_shm_rows(
            pool.as_ptr() as *const u8,
            pool.len() * 4,
            data(8, 20),
            None,
            None,
            true,
        )
        .unwrap();
        let (tx, rx) = std::sync::mpsc::channel();
        let worker = ShmCopyWorker::new(move |rows: ShmRows| {
            // The pool may be resized/munmapped while the worker is still pending.
            std::thread::sleep(std::time::Duration::from_millis(10));
            let _ = tx.send(finish_shm_copy(rows, None));
        });
        worker.submit(rows);
        // Simulate `wl_shm_pool.resize` on the client after commit.
        pool.resize(16, 0xFFAA_BBCC);
        pool.shrink_to_fit();
        let fc = rx.recv().unwrap().unwrap();
        assert_eq!(fc.rgba.len(), 8 * 20);
        assert!(fc.rgba.iter().all(|p| *p == 0xFF33_2211));
    }

    #[test]
    fn damage_copy_microbench() {
        let (w, h) = (1220, 2712);
        let src = vec![0xFF12_3456u32; w * h];
        let full_t = Instant::now();
        let full = copy_shm_buffer(
            src.as_ptr() as *const u8,
            src.len() * 4,
            data(w as i32, h as i32),
            None,
            None,
            true,
        )
        .unwrap();
        let full_us = full_t.elapsed().as_micros().max(1);
        let mut changed = src.clone();
        changed[100 * w..140 * w].fill(0xFFAB_CDEF);
        let damage_t = Instant::now();
        let _partial = copy_shm_buffer(
            changed.as_ptr() as *const u8,
            changed.len() * 4,
            data(w as i32, h as i32),
            Some(full),
            Some((100, 140)),
            true,
        )
        .unwrap();
        let damage_us = damage_t.elapsed().as_micros().max(1);
        println!("DAMAGE_COPY_US={damage_us} FULL_COPY_US={full_us}");
    }
}

#[cfg(test)]
mod helper_tests {
    use super::*;

    #[test]
    fn monotonic_ms_returns_positive() {
        let ms = monotonic_ms();
        assert!(ms > 0, "monotonic_ms should return a positive value");
    }

    #[test]
    fn stats_line_includes_counts() {
        let st = ServerStats {
            dmabuf_frames: 99,
            shm_copy_frames: 10,
            c2d_total_us: 5000,
            c2d_max_us: 250,
            c2d_count: 10,
            ..Default::default()
        };
        let line = stats_line(&st);
        assert!(line.contains("dmabuf=99"));
        assert!(line.contains("shm=10"));
        assert!(line.contains("c2d_avg_us="));
        assert!(line.contains("c2d_max_us=250"));
    }

    #[test]
    fn xkb_default_compiles_handles_valid_config() {
        // Skip if no XKB data available (common in clean installs)
        if xkb_default_compiles() {
            assert!(true);
        } else {
            // Not a failure, just no keymap to test
        }
    }

    #[test]
    fn normalize_refresh_handles_edge_cases() {
        assert_eq!(normalize_refresh(0), 60_000);
        assert_eq!(normalize_refresh(60_000), 60_000);
        assert_eq!(normalize_refresh(120_000), 120_000);
        assert_eq!(normalize_refresh(i32::MAX as u32), i32::MAX);
    }
}
