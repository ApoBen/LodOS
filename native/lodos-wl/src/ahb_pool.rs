// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
//! Pure-logic AHardwareBuffer swapchain slot state machine and allocator trait
//! (`docs/design/wsi-ahb-export.md`, step T220-3).

#![cfg(unix)]

use std::{
    collections::BTreeMap,
    fmt, io,
    os::unix::io::{AsFd, AsRawFd, BorrowedFd, FromRawFd, OwnedFd, RawFd},
};

/// Default triple-buffered slot count per surface (`docs/design/wsi-ahb-export.md`).
pub const DEFAULT_MAX_SLOTS: usize = 4;

/// Buffer metadata + backing dma-buf / memfd handle returned by [`BufferAllocator::alloc`].
#[derive(Debug)]
pub struct AllocatedBuffer {
    pub fd: OwnedFd,
    pub width: u32,
    pub height: u32,
    pub stride_bytes: u32,
    pub format: u32,
    pub modifier: u64,
    pub size_bytes: usize,
    /// Host object that must outlive the fd (e.g. the `AHardwareBuffer*` behind a gralloc dma-buf).
    pub host: Option<HostHandle>,
}

/// Opaque host pointer + its release fn, dropped together with the slot (T389 AHardwareBuffer).
pub struct HostHandle {
    ptr: usize,
    release: unsafe fn(usize),
}

impl HostHandle {
    pub fn new(ptr: usize, release: unsafe fn(usize)) -> Self {
        Self { ptr, release }
    }

    pub fn ptr(&self) -> usize {
        self.ptr
    }
}

impl fmt::Debug for HostHandle {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "HostHandle({:#x})", self.ptr)
    }
}

impl Drop for HostHandle {
    fn drop(&mut self) {
        // SAFETY: `release` was paired with `ptr` at construction and runs exactly once.
        unsafe { (self.release)(self.ptr) }
    }
}

impl AllocatedBuffer {
    /// Returns a borrowed view of the backing descriptor for read/dup/IPC.
    pub fn as_fd(&self) -> BorrowedFd<'_> {
        self.fd.as_fd()
    }

    /// Duplicates the backing descriptor with `F_DUPFD_CLOEXEC`.
    pub fn try_clone_fd(&self) -> io::Result<OwnedFd> {
        // SAFETY: `self.fd` is a valid open descriptor owned by `self`.
        let raw = unsafe { libc::fcntl(self.fd.as_raw_fd(), libc::F_DUPFD_CLOEXEC, 0) };
        if raw < 0 {
            return Err(io::Error::last_os_error());
        }
        // SAFETY: `fcntl(F_DUPFD_CLOEXEC)` returns a new, independent open descriptor.
        Ok(unsafe { OwnedFd::from_raw_fd(raw) })
    }
}

/// Lifecycle state of one swapchain buffer slot.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SlotStateKind {
    Free,
    GuestOwned,
    Presented,
    HostSampling,
    Released,
}

#[derive(Debug)]
enum SlotState {
    Free,
    GuestOwned {
        buf: AllocatedBuffer,
    },
    Presented {
        buf: AllocatedBuffer,
        acquire_fence: Option<OwnedFd>,
    },
    HostSampling {
        buf: AllocatedBuffer,
    },
    Released {
        buf: AllocatedBuffer,
        release_fence: Option<OwnedFd>,
    },
}

impl SlotState {
    fn kind(&self) -> SlotStateKind {
        match self {
            Self::Free => SlotStateKind::Free,
            Self::GuestOwned { .. } => SlotStateKind::GuestOwned,
            Self::Presented { .. } => SlotStateKind::Presented,
            Self::HostSampling { .. } => SlotStateKind::HostSampling,
            Self::Released { .. } => SlotStateKind::Released,
        }
    }

    fn buffer(&self) -> Option<&AllocatedBuffer> {
        match self {
            Self::Free => None,
            Self::GuestOwned { buf }
            | Self::Presented { buf, .. }
            | Self::HostSampling { buf }
            | Self::Released { buf, .. } => Some(buf),
        }
    }
}

/// Errors returned by [`BufferAllocator`] and [`SlotPool`] state transitions.
#[derive(Debug)]
pub enum PoolError {
    InvalidDimensions {
        width: u32,
        height: u32,
    },
    PoolFull {
        max_slots: usize,
    },
    UnknownSlot(u32),
    IllegalTransition {
        slot_id: u32,
        from: SlotStateKind,
        action: &'static str,
    },
    AllocFailed(io::Error),
}

impl fmt::Display for PoolError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::InvalidDimensions { width, height } => {
                write!(f, "invalid buffer dimensions {width}x{height}")
            }
            Self::PoolFull { max_slots } => {
                write!(f, "slot pool exhausted (max_slots={max_slots})")
            }
            Self::UnknownSlot(id) => write!(f, "unknown or free slot id {id}"),
            Self::IllegalTransition {
                slot_id,
                from,
                action,
            } => {
                write!(
                    f,
                    "illegal action '{action}' on slot {slot_id} in state {from:?}"
                )
            }
            Self::AllocFailed(e) => write!(f, "buffer allocation failed: {e}"),
        }
    }
}

impl std::error::Error for PoolError {
    fn source(&self) -> Option<&(dyn std::error::Error + 'static)> {
        match self {
            Self::AllocFailed(e) => Some(e),
            _ => None,
        }
    }
}

impl From<io::Error> for PoolError {
    fn from(err: io::Error) -> Self {
        Self::AllocFailed(err)
    }
}

/// Abstraction over buffer backing allocation (`MemfdAllocator` on PC, `AHardwareBuffer` on Android).
pub trait BufferAllocator {
    fn alloc(
        &mut self,
        w: u32,
        h: u32,
        format: u32,
        usage: u64,
    ) -> Result<AllocatedBuffer, PoolError>;
}

/// PC Linux test allocator backed by `memfd_create` + `ftruncate` with 64-byte row alignment.
#[cfg(any(target_os = "linux", target_os = "android"))] // bionic is linux too: AHB serve + allocators must build on the phone
#[derive(Debug, Default, Clone, Copy)]
pub struct MemfdAllocator;

#[cfg(any(target_os = "linux", target_os = "android"))] // bionic is linux too: AHB serve + allocators must build on the phone
impl MemfdAllocator {
    /// Computes 64-byte aligned stride in bytes for 4-byte-per-pixel RGBA/XBGR buffers.
    pub fn aligned_stride(width: u32) -> Option<u32> {
        let raw = width.checked_mul(4)?;
        let rem = raw % 64;
        if rem == 0 {
            Some(raw)
        } else {
            raw.checked_add(64 - rem)
        }
    }
}

#[cfg(any(target_os = "linux", target_os = "android"))] // bionic is linux too: AHB serve + allocators must build on the phone
impl BufferAllocator for MemfdAllocator {
    fn alloc(
        &mut self,
        w: u32,
        h: u32,
        format: u32,
        _usage: u64,
    ) -> Result<AllocatedBuffer, PoolError> {
        if w == 0 || h == 0 {
            return Err(PoolError::InvalidDimensions {
                width: w,
                height: h,
            });
        }
        let stride_bytes = Self::aligned_stride(w).ok_or(PoolError::InvalidDimensions {
            width: w,
            height: h,
        })?;
        let size_bytes = (stride_bytes as usize).checked_mul(h as usize).ok_or(
            PoolError::InvalidDimensions {
                width: w,
                height: h,
            },
        )?;

        // T289: LODOS_AHB_DMAHEAP=<name|path> allocates the slot from a real dma-heap (phone; no memfd fallback).
        if let Ok(heap) = std::env::var("LODOS_AHB_DMAHEAP") {
            let fd = dmaheap_alloc(&heap, size_bytes)?;
            return Ok(AllocatedBuffer {
                fd,
                width: w,
                height: h,
                stride_bytes,
                format,
                modifier: 0,
                size_bytes,
                host: None,
            });
        }
        let name = b"lodos_ahb_slot\0";
        // SAFETY: `name` is NUL-terminated static string; kernel creates a new memfd on Linux.
        let raw_fd = unsafe {
            libc::syscall(
                libc::SYS_memfd_create,
                name.as_ptr().cast::<libc::c_char>(),
                (libc::MFD_CLOEXEC | libc::MFD_ALLOW_SEALING) as libc::c_uint,
            )
        };
        if raw_fd < 0 {
            return Err(PoolError::AllocFailed(io::Error::last_os_error()));
        }
        // SAFETY: `memfd_create` succeeded and returned an owned open fd.
        let fd = unsafe { OwnedFd::from_raw_fd(raw_fd as RawFd) };
        let len_off: libc::off_t =
            size_bytes
                .try_into()
                .map_err(|_| PoolError::InvalidDimensions {
                    width: w,
                    height: h,
                })?;
        // SAFETY: `fd` is a valid open writable memfd; `ftruncate` sets its byte length.
        let rc = unsafe { libc::ftruncate(fd.as_raw_fd(), len_off) };
        if rc < 0 {
            return Err(PoolError::AllocFailed(io::Error::last_os_error()));
        }
        // T273: LODOS_AHB_UDMABUF=1 hands out a udmabuf (real dmabuf) so guest EGL can import it.
        let fd = if std::env::var("LODOS_AHB_UDMABUF").as_deref() == Ok("1") {
            udmabuf_from_memfd(fd, size_bytes)?
        } else {
            fd
        };

        Ok(AllocatedBuffer {
            fd,
            width: w,
            height: h,
            stride_bytes,
            format,
            modifier: 0,
            size_bytes,
            host: None,
        })
    }
}

/// Allocates a page-rounded dma-buf from `/dev/dma_heap/<heap>` (or an absolute path).
#[cfg(any(target_os = "linux", target_os = "android"))] // bionic is linux too: AHB serve + allocators must build on the phone
pub fn dmaheap_alloc(heap: &str, size_bytes: usize) -> Result<OwnedFd, PoolError> {
    #[repr(C)]
    struct DmaHeapAlloc {
        len: u64,
        fd: u32,
        fd_flags: u32,
        heap_flags: u64,
    }
    const DMA_HEAP_IOCTL_ALLOC: libc::Ioctl = 0xC018_4800u32 as libc::Ioctl; // _IOWR('H', 0, struct dma_heap_allocation_data)
    let err = || PoolError::AllocFailed(io::Error::last_os_error());
    let path = if heap.starts_with('/') {
        heap.to_string()
    } else {
        format!("/dev/dma_heap/{heap}")
    };
    let cpath = std::ffi::CString::new(path).map_err(|_| {
        PoolError::AllocFailed(io::Error::new(
            io::ErrorKind::InvalidInput,
            "heap name has NUL",
        ))
    })?;
    // SAFETY: plain syscalls; struct layout matches linux/dma-heap.h; the heap fd is owned and closed on drop.
    unsafe {
        let dev = libc::open(cpath.as_ptr(), libc::O_RDONLY | libc::O_CLOEXEC);
        if dev < 0 {
            return Err(err());
        }
        let dev = OwnedFd::from_raw_fd(dev);
        let mut arg = DmaHeapAlloc {
            len: (size_bytes.div_ceil(4096) * 4096) as u64,
            fd: 0,
            fd_flags: (libc::O_RDWR | libc::O_CLOEXEC) as u32,
            heap_flags: 0,
        };
        if libc::ioctl(dev.as_raw_fd(), DMA_HEAP_IOCTL_ALLOC, &mut arg) < 0 {
            return Err(err());
        }
        Ok(OwnedFd::from_raw_fd(arg.fd as RawFd))
    }
}

/// Wraps a sealable memfd into a udmabuf fd (`/dev/udmabuf`); memfd pages stay alive via the udmabuf.
#[cfg(any(target_os = "linux", target_os = "android"))] // bionic is linux too: AHB serve + allocators must build on the phone
fn udmabuf_from_memfd(memfd: OwnedFd, size_bytes: usize) -> Result<OwnedFd, PoolError> {
    #[repr(C)]
    struct UdmabufCreate {
        memfd: u32,
        flags: u32,
        offset: u64,
        size: u64,
    }
    const UDMABUF_CREATE: libc::c_ulong = 0x4018_7542; // _IOW('u', 0x42, struct udmabuf_create)
    let page = 4096usize;
    let size = size_bytes.div_ceil(page) * page;
    let err = || PoolError::AllocFailed(io::Error::last_os_error());
    // SAFETY: plain syscalls on fds we own; struct layout matches linux/udmabuf.h.
    unsafe {
        if libc::ftruncate(memfd.as_raw_fd(), size as libc::off_t) < 0
            || libc::fcntl(memfd.as_raw_fd(), libc::F_ADD_SEALS, libc::F_SEAL_SHRINK) < 0
        {
            return Err(err());
        }
        let dev = libc::open(c"/dev/udmabuf".as_ptr(), libc::O_RDWR | libc::O_CLOEXEC);
        if dev < 0 {
            return Err(err());
        }
        let dev = OwnedFd::from_raw_fd(dev);
        let arg = UdmabufCreate {
            memfd: memfd.as_raw_fd() as u32,
            flags: 1, /* CLOEXEC */
            offset: 0,
            size: size as u64,
        };
        let fd = libc::ioctl(dev.as_raw_fd(), UDMABUF_CREATE as _, &arg);
        if fd < 0 {
            return Err(err());
        }
        Ok(OwnedFd::from_raw_fd(fd))
    }
}

/// Swapchain buffer slot state machine for a single Wayland surface.
#[derive(Debug)]
pub struct SlotPool {
    surface_id: u32,
    slots: Vec<SlotState>,
}

impl SlotPool {
    /// Creates an empty pool with `max_slots` capacity (`0` slots clamped to `1`).
    pub fn new(surface_id: u32, max_slots: usize) -> Self {
        let cap = max_slots.max(1);
        let mut slots = Vec::with_capacity(cap);
        for _ in 0..cap {
            slots.push(SlotState::Free);
        }
        Self { surface_id, slots }
    }

    pub fn surface_id(&self) -> u32 {
        self.surface_id
    }

    pub fn capacity(&self) -> usize {
        self.slots.len()
    }

    pub fn active_count(&self) -> usize {
        self.slots
            .iter()
            .filter(|s| !matches!(s, SlotState::Free))
            .count()
    }

    pub fn state_of(&self, slot_id: u32) -> Option<SlotStateKind> {
        self.slots.get(slot_id as usize).map(SlotState::kind)
    }

    pub fn buffer(&self, slot_id: u32) -> Option<&AllocatedBuffer> {
        self.slots.get(slot_id as usize).and_then(SlotState::buffer)
    }

    /// Allocates the lowest free slot (`Free -> GuestOwned`), returning `(slot_id, &AllocatedBuffer)`.
    pub fn alloc_slot<A: BufferAllocator>(
        &mut self,
        allocator: &mut A,
        width: u32,
        height: u32,
        format: u32,
        usage: u64,
    ) -> Result<(u32, &AllocatedBuffer), PoolError> {
        let idx = self
            .slots
            .iter()
            .position(|s| matches!(s, SlotState::Free))
            .ok_or(PoolError::PoolFull {
                max_slots: self.slots.len(),
            })?;
        let buf = allocator.alloc(width, height, format, usage)?;
        self.slots[idx] = SlotState::GuestOwned { buf };
        match self.slots.get(idx).and_then(SlotState::buffer) {
            Some(b) => Ok((idx as u32, b)),
            None => Err(PoolError::UnknownSlot(idx as u32)),
        }
    }

    /// Marks a `GuestOwned` slot as `Presented` with an optional `acquire_fence`.
    pub fn present(
        &mut self,
        slot_id: u32,
        acquire_fence: Option<OwnedFd>,
    ) -> Result<(), PoolError> {
        let slot = self
            .slots
            .get_mut(slot_id as usize)
            .ok_or(PoolError::UnknownSlot(slot_id))?;
        let prev = std::mem::replace(slot, SlotState::Free);
        match prev {
            SlotState::GuestOwned { buf } => {
                *slot = SlotState::Presented { buf, acquire_fence };
                Ok(())
            }
            other => {
                let kind = other.kind();
                *slot = other;
                Err(match kind {
                    SlotStateKind::Free => PoolError::UnknownSlot(slot_id),
                    _ => PoolError::IllegalTransition {
                        slot_id,
                        from: kind,
                        action: "present",
                    },
                })
            }
        }
    }

    /// Transitions `Presented -> HostSampling`, returning `(buffer_ref, acquire_fence)`.
    pub fn begin_sampling(
        &mut self,
        slot_id: u32,
    ) -> Result<(&AllocatedBuffer, Option<OwnedFd>), PoolError> {
        let idx = slot_id as usize;
        let slot = self
            .slots
            .get_mut(idx)
            .ok_or(PoolError::UnknownSlot(slot_id))?;
        let prev = std::mem::replace(slot, SlotState::Free);
        let fence = match prev {
            SlotState::Presented { buf, acquire_fence } => {
                *slot = SlotState::HostSampling { buf };
                acquire_fence
            }
            other => {
                let kind = other.kind();
                *slot = other;
                return Err(match kind {
                    SlotStateKind::Free => PoolError::UnknownSlot(slot_id),
                    _ => PoolError::IllegalTransition {
                        slot_id,
                        from: kind,
                        action: "begin_sampling",
                    },
                });
            }
        };
        match self.slots.get(idx).and_then(SlotState::buffer) {
            Some(b) => Ok((b, fence)),
            None => Err(PoolError::UnknownSlot(slot_id)),
        }
    }

    /// Transitions `HostSampling -> Released`, storing an optional host `release_fence`.
    pub fn finish_sampling(
        &mut self,
        slot_id: u32,
        release_fence: Option<OwnedFd>,
    ) -> Result<(), PoolError> {
        let slot = self
            .slots
            .get_mut(slot_id as usize)
            .ok_or(PoolError::UnknownSlot(slot_id))?;
        let prev = std::mem::replace(slot, SlotState::Free);
        match prev {
            SlotState::HostSampling { buf } => {
                *slot = SlotState::Released { buf, release_fence };
                Ok(())
            }
            other => {
                let kind = other.kind();
                *slot = other;
                Err(match kind {
                    SlotStateKind::Free => PoolError::UnknownSlot(slot_id),
                    _ => PoolError::IllegalTransition {
                        slot_id,
                        from: kind,
                        action: "finish_sampling",
                    },
                })
            }
        }
    }

    /// Transitions `Released -> GuestOwned`, yielding any `release_fence` to send back to the guest.
    pub fn acquire_released(&mut self, slot_id: u32) -> Result<Option<OwnedFd>, PoolError> {
        let slot = self
            .slots
            .get_mut(slot_id as usize)
            .ok_or(PoolError::UnknownSlot(slot_id))?;
        let prev = std::mem::replace(slot, SlotState::Free);
        match prev {
            SlotState::Released { buf, release_fence } => {
                *slot = SlotState::GuestOwned { buf };
                Ok(release_fence)
            }
            other => {
                let kind = other.kind();
                *slot = other;
                Err(match kind {
                    SlotStateKind::Free => PoolError::UnknownSlot(slot_id),
                    _ => PoolError::IllegalTransition {
                        slot_id,
                        from: kind,
                        action: "acquire_released",
                    },
                })
            }
        }
    }

    /// Frees an active slot (`any non-Free -> Free`), dropping its buffer and any pending fence fd.
    pub fn free_slot(&mut self, slot_id: u32) -> Result<(), PoolError> {
        let slot = self
            .slots
            .get_mut(slot_id as usize)
            .ok_or(PoolError::UnknownSlot(slot_id))?;
        if matches!(slot, SlotState::Free) {
            return Err(PoolError::UnknownSlot(slot_id));
        }
        *slot = SlotState::Free;
        Ok(())
    }

    /// Drops every slot in the pool cleanly (used on resize or client disconnect).
    pub fn free_all(&mut self) {
        for slot in &mut self.slots {
            *slot = SlotState::Free;
        }
    }

    /// Drops all existing slots and allocates `count` fresh slots with the new dimensions.
    pub fn resize<A: BufferAllocator>(
        &mut self,
        allocator: &mut A,
        count: usize,
        width: u32,
        height: u32,
        format: u32,
        usage: u64,
    ) -> Result<Vec<u32>, PoolError> {
        if count > self.slots.len() {
            return Err(PoolError::PoolFull {
                max_slots: self.slots.len(),
            });
        }
        self.free_all();
        let mut ids = Vec::with_capacity(count);
        for _ in 0..count {
            match self.alloc_slot(allocator, width, height, format, usage) {
                Ok((id, _)) => ids.push(id),
                Err(e) => {
                    self.free_all();
                    return Err(e);
                }
            }
        }
        Ok(ids)
    }
}

/// Manages per-surface [`SlotPool`] instances for a single guest connection.
#[derive(Debug)]
pub struct MultiSurfacePool {
    max_slots_per_surface: usize,
    pools: BTreeMap<u32, SlotPool>,
}

impl MultiSurfacePool {
    pub fn new(max_slots_per_surface: usize) -> Self {
        Self {
            max_slots_per_surface: max_slots_per_surface.max(1),
            pools: BTreeMap::new(),
        }
    }

    pub fn pool_mut(&mut self, surface_id: u32) -> &mut SlotPool {
        let cap = self.max_slots_per_surface;
        self.pools
            .entry(surface_id)
            .or_insert_with(|| SlotPool::new(surface_id, cap))
    }

    pub fn get(&self, surface_id: u32) -> Option<&SlotPool> {
        self.pools.get(&surface_id)
    }

    pub fn get_mut(&mut self, surface_id: u32) -> Option<&mut SlotPool> {
        self.pools.get_mut(&surface_id)
    }

    pub fn remove_surface(&mut self, surface_id: u32) {
        self.pools.remove(&surface_id);
    }

    pub fn surface_count(&self) -> usize {
        self.pools.len()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::{fs, io::Write};

    #[test]
    fn dmaheap_alloc_maps_and_writes() {
        let Ok(heap) = std::env::var("LODOS_AHB_DMAHEAP") else {
            return; // T289: needs a readable dma-heap (set LODOS_AHB_DMAHEAP)
        };
        let fd = dmaheap_alloc(&heap, 5000).expect("dma-heap alloc");
        // SAFETY: shared RW mapping of the 8192-byte dma-buf, unmapped below.
        let p = unsafe {
            libc::mmap(
                std::ptr::null_mut(),
                8192,
                libc::PROT_READ | libc::PROT_WRITE,
                libc::MAP_SHARED,
                fd.as_raw_fd(),
                0,
            )
        };
        assert_ne!(p, libc::MAP_FAILED);
        unsafe {
            *(p as *mut u8) = 7;
            assert_eq!(*(p as *const u8), 7);
            libc::munmap(p, 8192)
        };
    }

    #[test]
    fn udmabuf_wrap_shares_memfd_pages() {
        let buf = MemfdAllocator
            .alloc(16, 4, 0x3432_4241, 0)
            .expect("memfd alloc");
        // SAFETY: valid fd and 1-byte source buffer.
        assert_eq!(
            unsafe { libc::pwrite(buf.fd.as_raw_fd(), b"\xab".as_ptr().cast(), 1, 0) },
            1
        );
        let Ok(u) = udmabuf_from_memfd(buf.try_clone_fd().unwrap(), buf.size_bytes) else {
            return; // no /dev/udmabuf access on this host
        };
        // SAFETY: read-only mapping of the udmabuf fd, unmapped below.
        let p = unsafe {
            libc::mmap(
                std::ptr::null_mut(),
                4096,
                libc::PROT_READ,
                libc::MAP_SHARED,
                u.as_raw_fd(),
                0,
            )
        };
        assert_ne!(p, libc::MAP_FAILED);
        assert_eq!(unsafe { *(p as *const u8) }, 0xab);
        unsafe { libc::munmap(p, 4096) };
    }

    fn make_pipe_read_end() -> OwnedFd {
        let (read_end, _write_end) = make_pipe_probe();
        read_end
    }

    /// Creates a pipe and returns `(read_end, write_end)`. Tests keep the write
    /// end as a liveness probe for the read end handed to the pool.
    fn make_pipe_probe() -> (OwnedFd, OwnedFd) {
        let mut fds = [-1; 2];
        // SAFETY: `fds` is a valid 2-element array for `pipe2`.
        let rc = unsafe { libc::pipe2(fds.as_mut_ptr(), libc::O_CLOEXEC) };
        assert_eq!(rc, 0, "pipe2 failed");
        // SAFETY: `pipe2` opened both fds and returned two independent owned descriptors.
        unsafe { (OwnedFd::from_raw_fd(fds[0]), OwnedFd::from_raw_fd(fds[1])) }
    }

    /// Returns `true` when every read end of the pipe behind `write_end` has
    /// been closed. Writing raises `EPIPE` only once no reader remains, so this
    /// checks closure of that specific fd rather than a process-wide fd count
    /// (which other test threads mutate concurrently).
    fn read_end_closed(write_end: &OwnedFd) -> bool {
        // SAFETY: `write_end` is a valid open descriptor and the byte pointer is
        // valid for the single byte written.
        let rc = unsafe { libc::write(write_end.as_raw_fd(), b"x".as_ptr().cast(), 1) };
        if rc >= 0 {
            return false;
        }
        io::Error::last_os_error().raw_os_error() == Some(libc::EPIPE)
    }

    /// Test allocator that gives the pool a pipe read end as the buffer fd so
    /// the test can prove the pool actually closed that exact descriptor.
    struct PipeAllocator {
        buffer_probe: Option<OwnedFd>,
    }

    impl BufferAllocator for PipeAllocator {
        fn alloc(
            &mut self,
            w: u32,
            h: u32,
            format: u32,
            _usage: u64,
        ) -> Result<AllocatedBuffer, PoolError> {
            let (read_end, write_end) = make_pipe_probe();
            self.buffer_probe = Some(write_end);
            Ok(AllocatedBuffer {
                fd: read_end,
                width: w,
                height: h,
                stride_bytes: w * 4,
                format,
                modifier: 0,
                size_bytes: (w as usize) * (h as usize) * 4,
                host: None,
            })
        }
    }

    impl PipeAllocator {
        fn take_buffer_probe(&mut self) -> OwnedFd {
            self.buffer_probe
                .take()
                .expect("alloc must set a buffer probe")
        }
    }

    #[test]
    fn full_slot_lifecycle_cycle() {
        let mut alloc = MemfdAllocator;
        let mut pool = SlotPool::new(10, DEFAULT_MAX_SLOTS);
        let (slot_id, buf) = pool.alloc_slot(&mut alloc, 64, 32, 1, 0).expect("alloc");
        assert_eq!(slot_id, 0);
        assert_eq!(buf.width, 64);
        assert_eq!(pool.state_of(slot_id), Some(SlotStateKind::GuestOwned));

        let acq = make_pipe_read_end();
        pool.present(slot_id, Some(acq)).expect("present");
        assert_eq!(pool.state_of(slot_id), Some(SlotStateKind::Presented));

        let (_b, got_acq) = pool.begin_sampling(slot_id).expect("begin_sampling");
        assert!(got_acq.is_some());
        assert_eq!(pool.state_of(slot_id), Some(SlotStateKind::HostSampling));

        let rel = make_pipe_read_end();
        pool.finish_sampling(slot_id, Some(rel))
            .expect("finish_sampling");
        assert_eq!(pool.state_of(slot_id), Some(SlotStateKind::Released));

        let got_rel = pool.acquire_released(slot_id).expect("acquire_released");
        assert!(got_rel.is_some());
        assert_eq!(pool.state_of(slot_id), Some(SlotStateKind::GuestOwned));

        pool.free_slot(slot_id).expect("free_slot");
        assert_eq!(pool.state_of(slot_id), Some(SlotStateKind::Free));
    }

    #[test]
    fn double_present_rejected() {
        let mut alloc = MemfdAllocator;
        let mut pool = SlotPool::new(1, DEFAULT_MAX_SLOTS);
        let (id, _) = pool.alloc_slot(&mut alloc, 16, 16, 1, 0).expect("alloc");
        pool.present(id, None).expect("first present");
        let err = pool
            .present(id, None)
            .expect_err("second present must fail");
        assert!(matches!(
            err,
            PoolError::IllegalTransition {
                slot_id: 0,
                from: SlotStateKind::Presented,
                action: "present",
            }
        ));
    }

    #[test]
    fn release_unknown_or_wrong_state_slot_rejected() {
        let mut alloc = MemfdAllocator;
        let mut pool = SlotPool::new(1, DEFAULT_MAX_SLOTS);
        assert!(matches!(pool.free_slot(0), Err(PoolError::UnknownSlot(0))));
        assert!(matches!(
            pool.free_slot(99),
            Err(PoolError::UnknownSlot(99))
        ));
        assert!(matches!(
            pool.finish_sampling(2, None),
            Err(PoolError::UnknownSlot(2))
        ));

        let (id, _) = pool.alloc_slot(&mut alloc, 8, 8, 1, 0).expect("alloc");
        let err = pool
            .acquire_released(id)
            .expect_err("cannot acquire GuestOwned");
        assert!(matches!(
            err,
            PoolError::IllegalTransition {
                from: SlotStateKind::GuestOwned,
                action: "acquire_released",
                ..
            }
        ));
    }

    #[test]
    fn slot_exhaustion_and_lowest_id_reuse() {
        let mut alloc = MemfdAllocator;
        let mut pool = SlotPool::new(1, 3);
        let (s0, _) = pool.alloc_slot(&mut alloc, 8, 8, 1, 0).expect("s0");
        let (s1, _) = pool.alloc_slot(&mut alloc, 8, 8, 1, 0).expect("s1");
        let (s2, _) = pool.alloc_slot(&mut alloc, 8, 8, 1, 0).expect("s2");
        assert_eq!((s0, s1, s2), (0, 1, 2));
        assert!(matches!(
            pool.alloc_slot(&mut alloc, 8, 8, 1, 0),
            Err(PoolError::PoolFull { max_slots: 3 })
        ));

        pool.free_slot(1).expect("free slot 1");
        assert_eq!(pool.active_count(), 2);
        let (reused, _) = pool.alloc_slot(&mut alloc, 8, 8, 1, 0).expect("reuse 1");
        assert_eq!(reused, 1);
    }

    #[test]
    fn resize_drops_old_and_reallocs_all_slots() {
        let mut alloc = MemfdAllocator;
        let mut pool = SlotPool::new(5, 3);
        let _ = pool.alloc_slot(&mut alloc, 32, 32, 1, 0).expect("s0");
        let _ = pool.alloc_slot(&mut alloc, 32, 32, 1, 0).expect("s1");
        pool.present(0, None).expect("present s0");

        let new_ids = pool.resize(&mut alloc, 3, 128, 64, 2, 0).expect("resize");
        assert_eq!(new_ids, vec![0, 1, 2]);
        assert_eq!(pool.active_count(), 3);
        for id in new_ids {
            assert_eq!(pool.state_of(id), Some(SlotStateKind::GuestOwned));
            let buf = pool.buffer(id).expect("buffer");
            assert_eq!((buf.width, buf.height, buf.format), (128, 64, 2));
        }
    }

    #[test]
    fn multi_surface_pool_isolation() {
        let mut alloc = MemfdAllocator;
        let mut mgr = MultiSurfacePool::new(3);
        let (a0, _) = mgr
            .pool_mut(101)
            .alloc_slot(&mut alloc, 16, 16, 1, 0)
            .expect("a0");
        let (b0, _) = mgr
            .pool_mut(202)
            .alloc_slot(&mut alloc, 32, 32, 1, 0)
            .expect("b0");
        assert_eq!((a0, b0), (0, 0));
        assert_eq!(mgr.surface_count(), 2);
        mgr.remove_surface(101);
        assert_eq!(mgr.surface_count(), 1);
        assert_eq!(mgr.get(202).expect("202").active_count(), 1);
    }

    #[test]
    fn zero_dimensions_rejected() {
        let mut alloc = MemfdAllocator;
        let mut pool = SlotPool::new(1, 3);
        assert!(matches!(
            pool.alloc_slot(&mut alloc, 0, 100, 1, 0),
            Err(PoolError::InvalidDimensions {
                width: 0,
                height: 100
            })
        ));
        assert!(matches!(
            pool.alloc_slot(&mut alloc, 100, 0, 1, 0),
            Err(PoolError::InvalidDimensions {
                width: 100,
                height: 0
            })
        ));
    }

    #[test]
    fn fence_and_buffer_fds_closed_on_drop_and_free() {
        // Verify closure of the specific fds handed to the pool: each pipe read
        // end given to the pool has its write end kept here, and EPIPE proves
        // no read end remains open. Unlike a process-wide descriptor census
        // this is unaffected by fds opened/closed by other test threads.
        let mut alloc = PipeAllocator { buffer_probe: None };
        let mut pool = SlotPool::new(1, 3);
        for _ in 0..5 {
            let (id, _) = pool.alloc_slot(&mut alloc, 64, 64, 1, 0).expect("alloc");
            let buf_probe = alloc.take_buffer_probe();

            let (acq_read, acq_probe) = make_pipe_probe();
            pool.present(id, Some(acq_read)).expect("present");

            let (_, got_acq) = pool.begin_sampling(id).expect("sample");
            assert!(
                !read_end_closed(&acq_probe),
                "acquire fence fd closed while still owned"
            );
            drop(got_acq);
            assert!(
                read_end_closed(&acq_probe),
                "acquire fence fd leaked after drop"
            );

            let (rel_read, rel_probe) = make_pipe_probe();
            pool.finish_sampling(id, Some(rel_read)).expect("finish");
            assert!(
                !read_end_closed(&rel_probe),
                "release fence fd closed while still owned"
            );
            assert!(!read_end_closed(&buf_probe), "buffer fd closed before free");

            pool.free_slot(id).expect("free");
            assert!(
                read_end_closed(&rel_probe),
                "release fence fd leaked after free_slot"
            );
            assert!(
                read_end_closed(&buf_probe),
                "buffer fd leaked after free_slot"
            );
        }

        // Dropping the pool must close a still-presented acquire fence and buffer.
        let (id, _) = pool.alloc_slot(&mut alloc, 32, 32, 1, 0).expect("alloc");
        let buf_probe = alloc.take_buffer_probe();
        let (acq_read, acq_probe) = make_pipe_probe();
        pool.present(id, Some(acq_read)).expect("present");
        assert!(
            !read_end_closed(&acq_probe) && !read_end_closed(&buf_probe),
            "fds closed before pool drop"
        );
        drop(pool);
        assert!(
            read_end_closed(&acq_probe),
            "acquire fence fd leaked on pool drop"
        );
        assert!(read_end_closed(&buf_probe), "buffer fd leaked on pool drop");
    }

    #[test]
    fn memfd_allocator_size_stride_and_writable() {
        let mut alloc = MemfdAllocator;
        // width=100 -> raw=400 bytes -> 64-byte aligned stride = 448 bytes
        let buf = alloc.alloc(100, 10, 0x3432_4241, 0).expect("memfd alloc");
        assert_eq!(buf.stride_bytes, 448);
        assert_eq!(buf.size_bytes, 4480);

        let dup = buf.try_clone_fd().expect("clone fd");
        let mut f = fs::File::from(dup);
        f.write_all(b"AHB-MEMFD").expect("write memfd");
        let md = f.metadata().expect("stat memfd");
        assert_eq!(md.len(), 4480);
    }

    struct FailingAllocator {
        fail_on_call: usize,
        calls: usize,
    }

    impl BufferAllocator for FailingAllocator {
        fn alloc(
            &mut self,
            w: u32,
            h: u32,
            format: u32,
            usage: u64,
        ) -> Result<AllocatedBuffer, PoolError> {
            self.calls += 1;
            if self.calls == self.fail_on_call {
                return Err(PoolError::AllocFailed(io::Error::new(
                    io::ErrorKind::OutOfMemory,
                    "injected alloc failure",
                )));
            }
            MemfdAllocator.alloc(w, h, format, usage)
        }
    }

    #[test]
    fn resize_rolls_back_cleanly_on_allocator_error() {
        let mut alloc = FailingAllocator {
            fail_on_call: 3,
            calls: 0,
        };
        let mut pool = SlotPool::new(1, 3);
        let _ = pool.alloc_slot(&mut alloc, 16, 16, 1, 0).expect("s0");
        let err = pool
            .resize(&mut alloc, 3, 64, 64, 1, 0)
            .expect_err("3rd alloc call fails");
        assert!(matches!(err, PoolError::AllocFailed(_)));
        assert_eq!(pool.active_count(), 0);
    }

    #[test]
    fn reject_oversized_resize_request() {
        let mut alloc = MemfdAllocator;
        let mut pool = SlotPool::new(1, 3);
        assert!(matches!(
            pool.resize(&mut alloc, 4, 16, 16, 1, 0),
            Err(PoolError::PoolFull { max_slots: 3 })
        ));
    }
}
