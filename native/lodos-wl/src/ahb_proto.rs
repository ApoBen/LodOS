// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
//! Wire protocol and `SCM_RIGHTS` fd passing over `AF_UNIX` `SOCK_SEQPACKET` for
//! zero-copy AHardwareBuffer WSI (`docs/design/wsi-ahb-export.md`, step T220-1).
//!
//! Wire framing is fixed 56-byte little-endian (`WIRE_SIZE`) matching `struct lodos_ahb_msg`
//! on the guest C side (`native/vk-bridge/icd/ahb_wsi_proto.h`).

#![cfg(unix)]

use std::{
    fmt, io, mem,
    os::unix::{
        io::{AsRawFd, BorrowedFd, FromRawFd, OwnedFd, RawFd},
        net::UnixStream,
    },
    ptr,
};

/// Magic tag `'LAHB'` encoded little-endian (`u32::from_le_bytes(*b"LAHB")`).
pub const MAGIC: u32 = 0x4248_414C;
/// Protocol version (`1`).
pub const VERSION: u16 = 1;
/// Serialized message byte length (`sizeof(struct lodos_ahb_msg)`).
pub const WIRE_SIZE: usize = 56;
/// Maximum file descriptors accepted in a single `SCM_RIGHTS` control buffer.
pub const MAX_FDS: usize = 4;
/// Default triple-buffered swapchain slot count advertised by `OP_HELLO`.
pub const DEFAULT_MAX_SLOTS: u32 = 4;

/// `DRM_FORMAT_ABGR8888` (`AHARDWAREBUFFER_FORMAT_R8G8B8A8_UNORM`).
pub const DRM_FORMAT_ABGR8888: u32 = 0x3432_4241;
/// `DRM_FORMAT_XBGR8888` (`AHARDWAREBUFFER_FORMAT_R8G8B8X8_UNORM`).
pub const DRM_FORMAT_XBGR8888: u32 = 0x3432_4258;
/// `DRM_FORMAT_MOD_LINEAR`.
pub const DRM_FORMAT_MOD_LINEAR: u64 = 0;

/// Bit 0 of `flags`: ancillary fd is attached (`acquire_sync_fd`, `release_sync_fd`, or `dmabuf_fd`).
pub const FLAG_HAS_FD: u32 = 1 << 0;
/// Bit 1 of `flags`: buffer orientation is Y-inverted relative to top-left origin.
pub const FLAG_Y_INVERTED: u32 = 1 << 1;

/// Wire opcodes defined in `docs/design/wsi-ahb-export.md` ("Opcodes and fd passing").
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[repr(u16)]
pub enum Opcode {
    Hello = 1,
    AllocSlot = 2,
    AllocReply = 3,
    Present = 4,
    Release = 5,
    FreeSlot = 6,
}

impl Opcode {
    /// Converts a raw `u16` opcode value into [`Opcode`], rejecting unknown values.
    pub const fn from_u16(raw: u16) -> Result<Self, ProtoError> {
        match raw {
            1 => Ok(Self::Hello),
            2 => Ok(Self::AllocSlot),
            3 => Ok(Self::AllocReply),
            4 => Ok(Self::Present),
            5 => Ok(Self::Release),
            6 => Ok(Self::FreeSlot),
            _ => Err(ProtoError::UnknownOpcode(raw)),
        }
    }
}

/// Decoded AHB-WSI protocol message (little-endian 56-byte wire representation).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct AhbMsg {
    pub opcode: Opcode,
    pub req_id: u32,
    pub surface_id: u32,
    pub slot_id: u32,
    pub width: u32,
    pub height: u32,
    pub stride_bytes: u32,
    pub drm_fourcc: u32,
    pub drm_modifier: u64,
    pub status: i32,
    pub flags: u32,
}

impl AhbMsg {
    /// Constructs a new message with zeroed optional fields.
    pub const fn new(opcode: Opcode, req_id: u32) -> Self {
        Self {
            opcode,
            req_id,
            surface_id: 0,
            slot_id: 0,
            width: 0,
            height: 0,
            stride_bytes: 0,
            drm_fourcc: 0,
            drm_modifier: DRM_FORMAT_MOD_LINEAR,
            status: 0,
            flags: 0,
        }
    }

    /// Encodes the message into a fixed 56-byte little-endian array.
    pub fn to_bytes(&self) -> [u8; WIRE_SIZE] {
        let mut buf = [0u8; WIRE_SIZE];
        buf[0..4].copy_from_slice(&MAGIC.to_le_bytes());
        buf[4..6].copy_from_slice(&VERSION.to_le_bytes());
        buf[6..8].copy_from_slice(&(self.opcode as u16).to_le_bytes());
        buf[8..12].copy_from_slice(&self.req_id.to_le_bytes());
        buf[12..16].copy_from_slice(&self.surface_id.to_le_bytes());
        buf[16..20].copy_from_slice(&self.slot_id.to_le_bytes());
        buf[20..24].copy_from_slice(&self.width.to_le_bytes());
        buf[24..28].copy_from_slice(&self.height.to_le_bytes());
        buf[28..32].copy_from_slice(&self.stride_bytes.to_le_bytes());
        buf[32..36].copy_from_slice(&self.drm_fourcc.to_le_bytes());
        // buf[36..40] stays 0 (explicit alignment pad before 64-bit drm_modifier).
        buf[40..48].copy_from_slice(&self.drm_modifier.to_le_bytes());
        buf[48..52].copy_from_slice(&self.status.to_le_bytes());
        buf[52..56].copy_from_slice(&self.flags.to_le_bytes());
        buf
    }

    /// Decodes a message from a byte slice, rejecting bad length, magic, version, or opcode.
    pub fn decode(buf: &[u8]) -> Result<Self, ProtoError> {
        if buf.len() != WIRE_SIZE {
            return Err(ProtoError::BadLength {
                expected: WIRE_SIZE,
                got: buf.len(),
            });
        }
        let magic = read_u32(buf, 0)?;
        if magic != MAGIC {
            return Err(ProtoError::BadMagic(magic));
        }
        let version = read_u16(buf, 4)?;
        if version != VERSION {
            return Err(ProtoError::BadVersion(version));
        }
        let opcode = Opcode::from_u16(read_u16(buf, 6)?)?;
        Ok(Self {
            opcode,
            req_id: read_u32(buf, 8)?,
            surface_id: read_u32(buf, 12)?,
            slot_id: read_u32(buf, 16)?,
            width: read_u32(buf, 20)?,
            height: read_u32(buf, 24)?,
            stride_bytes: read_u32(buf, 28)?,
            drm_fourcc: read_u32(buf, 32)?,
            // bytes 36..40 are reserved alignment padding; ignored on decode
            drm_modifier: read_u64(buf, 40)?,
            status: read_i32(buf, 48)?,
            flags: read_u32(buf, 52)?,
        })
    }
}

/// Typed protocol and transport error (never panics on malformed wire input).
#[derive(Debug)]
pub enum ProtoError {
    BadLength {
        expected: usize,
        got: usize,
    },
    BadMagic(u32),
    BadVersion(u16),
    UnknownOpcode(u16),
    WrongFdCount {
        opcode: Opcode,
        expected: &'static str,
        got: usize,
    },
    TooManyFds(usize),
    Truncated,
    Eof,
    Io(io::Error),
}

impl fmt::Display for ProtoError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::BadLength { expected, got } => {
                write!(
                    f,
                    "bad message length: expected {expected} bytes, got {got}"
                )
            }
            Self::BadMagic(m) => write!(f, "bad magic: 0x{m:08x}"),
            Self::BadVersion(v) => write!(f, "unsupported protocol version: {v}"),
            Self::UnknownOpcode(op) => write!(f, "unknown opcode: {op}"),
            Self::WrongFdCount {
                opcode,
                expected,
                got,
            } => {
                write!(
                    f,
                    "wrong fd count for {opcode:?}: expected {expected}, got {got}"
                )
            }
            Self::TooManyFds(n) => write!(f, "too many fds: {n} > {MAX_FDS}"),
            Self::Truncated => write!(f, "message or control data truncated"),
            Self::Eof => write!(f, "peer closed socket"),
            Self::Io(e) => write!(f, "socket I/O error: {e}"),
        }
    }
}

impl std::error::Error for ProtoError {
    fn source(&self) -> Option<&(dyn std::error::Error + 'static)> {
        match self {
            Self::Io(e) => Some(e),
            _ => None,
        }
    }
}

impl From<io::Error> for ProtoError {
    fn from(err: io::Error) -> Self {
        Self::Io(err)
    }
}

/// Validates that `fd_count` and `FLAG_HAS_FD` agree with the message opcode and status.
pub fn validate_fds(msg: &AhbMsg, fd_count: usize) -> Result<(), ProtoError> {
    let has_fd_flag = (msg.flags & FLAG_HAS_FD) != 0;
    match msg.opcode {
        Opcode::Hello | Opcode::AllocSlot | Opcode::FreeSlot => {
            if fd_count != 0 || has_fd_flag {
                return Err(ProtoError::WrongFdCount {
                    opcode: msg.opcode,
                    expected: "0",
                    got: fd_count,
                });
            }
        }
        Opcode::AllocReply => {
            if msg.status == 0 {
                if fd_count != 1 {
                    return Err(ProtoError::WrongFdCount {
                        opcode: msg.opcode,
                        expected: "1 when status == 0",
                        got: fd_count,
                    });
                }
            } else if fd_count != 0 || has_fd_flag {
                return Err(ProtoError::WrongFdCount {
                    opcode: msg.opcode,
                    expected: "0 when status != 0",
                    got: fd_count,
                });
            }
        }
        Opcode::Present | Opcode::Release => {
            if fd_count > 1 || (has_fd_flag && fd_count != 1) || (!has_fd_flag && fd_count != 0) {
                return Err(ProtoError::WrongFdCount {
                    opcode: msg.opcode,
                    expected: if has_fd_flag {
                        "1 (FLAG_HAS_FD set)"
                    } else {
                        "0 (FLAG_HAS_FD clear)"
                    },
                    got: fd_count,
                });
            }
        }
    }
    Ok(())
}

/// Sends an [`AhbMsg`] and optional ancillary file descriptors over an `AF_UNIX` `SOCK_SEQPACKET` socket.
pub fn send_msg(
    sock: BorrowedFd<'_>,
    msg: &AhbMsg,
    fds: &[BorrowedFd<'_>],
) -> Result<(), ProtoError> {
    if fds.len() > MAX_FDS {
        return Err(ProtoError::TooManyFds(fds.len()));
    }
    validate_fds(msg, fds.len())?;
    let bytes = msg.to_bytes();
    send_raw_fds(sock, &bytes, fds)
}

/// Receives an [`AhbMsg`] and any attached [`OwnedFd`] handles from an `AF_UNIX` `SOCK_SEQPACKET` socket.
///
/// Any received file descriptors are immediately wrapped in [`OwnedFd`] before validation, so
/// malformed messages or fd-count mismatches automatically close all received fds on error.
pub fn recv_msg(sock: BorrowedFd<'_>) -> Result<(AhbMsg, Vec<OwnedFd>), ProtoError> {
    let mut buf = [0u8; WIRE_SIZE];
    let (n, fds) = recv_raw_fds(sock, &mut buf)?;
    let msg = AhbMsg::decode(&buf[..n])?;
    validate_fds(&msg, fds.len())?;
    Ok((msg, fds))
}

/// Creates a connected, `SOCK_CLOEXEC`-flagged `AF_UNIX` `SOCK_SEQPACKET` socketpair.
pub fn seqpacket_pair() -> io::Result<(UnixStream, UnixStream)> {
    let mut sv = [-1 as RawFd; 2];
    // SAFETY: `sv` points to a valid 2-element `c_int` array; kernel initializes both fds on success.
    let rc = unsafe {
        libc::socketpair(
            libc::AF_UNIX,
            libc::SOCK_SEQPACKET | libc::SOCK_CLOEXEC,
            0,
            sv.as_mut_ptr(),
        )
    };
    if rc < 0 {
        return Err(io::Error::last_os_error());
    }
    // SAFETY: `socketpair` succeeded and returned two new, distinct, open file descriptors in `sv`.
    unsafe {
        Ok((
            UnixStream::from_raw_fd(sv[0]),
            UnixStream::from_raw_fd(sv[1]),
        ))
    }
}

/// Sends `payload` and up to [`MAX_FDS`] file descriptors via `sendmsg` + `SCM_RIGHTS`.
fn send_raw_fds(
    sock: BorrowedFd<'_>,
    payload: &[u8],
    fds: &[BorrowedFd<'_>],
) -> Result<(), ProtoError> {
    if fds.len() > MAX_FDS {
        return Err(ProtoError::TooManyFds(fds.len()));
    }

    let raw_fds: [RawFd; MAX_FDS] = {
        let mut tmp = [-1; MAX_FDS];
        for (dst, fd) in tmp.iter_mut().zip(fds.iter()) {
            *dst = fd.as_raw_fd();
        }
        tmp
    };

    // SAFETY: `CMSG_SPACE` for `MAX_FDS` `c_int`s matches the aligned stack union size.
    const CTRL_CAP: usize =
        unsafe { libc::CMSG_SPACE(mem::size_of::<[RawFd; MAX_FDS]>() as u32) as usize };
    #[repr(C)]
    union CtrlBuf {
        bytes: [u8; CTRL_CAP],
        _align: libc::cmsghdr,
    }
    let mut ctrl = CtrlBuf {
        bytes: [0u8; CTRL_CAP],
    };

    let mut iov = libc::iovec {
        iov_base: payload.as_ptr() as *mut libc::c_void,
        iov_len: payload.len(),
    };

    // SAFETY: Zero-initializing `msghdr` handles platform-specific padding safely on both glibc and Bionic.
    let mut hdr: libc::msghdr = unsafe { mem::zeroed() };
    hdr.msg_iov = &mut iov;
    hdr.msg_iovlen = 1;

    if !fds.is_empty() {
        let fd_bytes = mem::size_of::<RawFd>() * fds.len();
        // SAFETY: `ctrl.bytes` is aligned to `cmsghdr` and has `CTRL_CAP >= CMSG_SPACE(fd_bytes)` capacity.
        unsafe {
            hdr.msg_control = ctrl.bytes.as_mut_ptr().cast();
            hdr.msg_controllen = libc::CMSG_SPACE(fd_bytes as u32) as _;
            let cmsg = libc::CMSG_FIRSTHDR(&hdr);
            if cmsg.is_null() {
                return Err(ProtoError::Io(io::Error::new(
                    io::ErrorKind::InvalidInput,
                    "CMSG_FIRSTHDR returned null",
                )));
            }
            (*cmsg).cmsg_level = libc::SOL_SOCKET;
            (*cmsg).cmsg_type = libc::SCM_RIGHTS;
            (*cmsg).cmsg_len = libc::CMSG_LEN(fd_bytes as u32) as _;
            ptr::copy_nonoverlapping(
                raw_fds.as_ptr().cast::<u8>(),
                libc::CMSG_DATA(cmsg),
                fd_bytes,
            );
        }
    }

    loop {
        // SAFETY: `sock` is a valid open fd; `iov` and optional `ctrl` remain live and valid for the call.
        let n = unsafe { libc::sendmsg(sock.as_raw_fd(), &hdr, libc::MSG_NOSIGNAL) };
        if n < 0 {
            let err = io::Error::last_os_error();
            if err.kind() == io::ErrorKind::Interrupted {
                continue;
            }
            return Err(ProtoError::Io(err));
        }
        if n as usize != payload.len() {
            return Err(ProtoError::BadLength {
                expected: payload.len(),
                got: n as usize,
            });
        }
        return Ok(());
    }
}

/// Receives a `SOCK_SEQPACKET` message and any `SCM_RIGHTS` file descriptors into `OwnedFd`.
fn recv_raw_fds(sock: BorrowedFd<'_>, buf: &mut [u8]) -> Result<(usize, Vec<OwnedFd>), ProtoError> {
    // SAFETY: `CMSG_SPACE` for `MAX_FDS` `c_int`s computes exact aligned ancillary buffer size.
    const CTRL_CAP: usize =
        unsafe { libc::CMSG_SPACE(mem::size_of::<[RawFd; MAX_FDS]>() as u32) as usize };
    #[repr(C)]
    union CtrlBuf {
        bytes: [u8; CTRL_CAP],
        _align: libc::cmsghdr,
    }
    let mut ctrl = CtrlBuf {
        bytes: [0u8; CTRL_CAP],
    };

    let mut iov = libc::iovec {
        iov_base: buf.as_mut_ptr().cast(),
        iov_len: buf.len(),
    };

    // SAFETY: Zero-initializing `msghdr` handles platform-specific padding safely on glibc and Bionic.
    let mut hdr: libc::msghdr = unsafe { mem::zeroed() };
    hdr.msg_iov = &mut iov;
    hdr.msg_iovlen = 1;
    // SAFETY: `ctrl.bytes` is aligned as `cmsghdr` and provides `CTRL_CAP` writable bytes.
    hdr.msg_control = unsafe { ctrl.bytes.as_mut_ptr().cast() };
    hdr.msg_controllen = CTRL_CAP as _;

    let n = loop {
        // SAFETY: `sock` is a valid open fd; `iov` and `ctrl` point to valid mutable stack buffers.
        let r = unsafe { libc::recvmsg(sock.as_raw_fd(), &mut hdr, libc::MSG_CMSG_CLOEXEC) };
        if r < 0 {
            let err = io::Error::last_os_error();
            if err.kind() == io::ErrorKind::Interrupted {
                continue;
            }
            return Err(ProtoError::Io(err));
        }
        break r as usize;
    };

    let mut fds = Vec::new();
    // SAFETY: Kernel populated `hdr.msg_control` up to `hdr.msg_controllen`; `CMSG_FIRSTHDR`/`CMSG_NXTHDR`
    // walk aligned control messages within bounds.
    let mut cmsg = unsafe { libc::CMSG_FIRSTHDR(&hdr) };
    while !cmsg.is_null() {
        // SAFETY: `cmsg` is non-null and points to a kernel-written `cmsghdr` inside `ctrl`.
        let (level, ty, len, data_ptr) = unsafe {
            (
                (*cmsg).cmsg_level,
                (*cmsg).cmsg_type,
                (*cmsg).cmsg_len as usize,
                libc::CMSG_DATA(cmsg),
            )
        };
        if level == libc::SOL_SOCKET && ty == libc::SCM_RIGHTS {
            // SAFETY: `CMSG_LEN(0)` gives the aligned header offset before the fd array.
            let hdr_len = unsafe { libc::CMSG_LEN(0) as usize };
            if len >= hdr_len {
                let data_bytes = len - hdr_len;
                let count = data_bytes / mem::size_of::<RawFd>();
                for i in 0..count {
                    let mut raw: RawFd = -1;
                    // SAFETY: `data_ptr.add(i * size_of::<RawFd>())` lies within the `cmsg_len` payload;
                    // wrapping each valid fd immediately in `OwnedFd` ensures zero leaks on later errors.
                    unsafe {
                        ptr::copy_nonoverlapping(
                            data_ptr.add(i * mem::size_of::<RawFd>()),
                            (&mut raw as *mut RawFd).cast::<u8>(),
                            mem::size_of::<RawFd>(),
                        );
                        if raw >= 0 {
                            fds.push(OwnedFd::from_raw_fd(raw));
                        }
                    }
                }
            }
        }
        // SAFETY: Advances `cmsg` within `hdr.msg_control` bounds.
        cmsg = unsafe { libc::CMSG_NXTHDR(&hdr, cmsg) };
    }

    if (hdr.msg_flags & (libc::MSG_TRUNC | libc::MSG_CTRUNC)) != 0 {
        // `fds` drops here, closing all received descriptors cleanly.
        return Err(ProtoError::Truncated);
    }
    if n == 0 && fds.is_empty() {
        return Err(ProtoError::Eof);
    }
    Ok((n, fds))
}

fn read_u16(buf: &[u8], off: usize) -> Result<u16, ProtoError> {
    let slice = buf.get(off..off + 2).ok_or(ProtoError::BadLength {
        expected: WIRE_SIZE,
        got: buf.len(),
    })?;
    let mut arr = [0u8; 2];
    arr.copy_from_slice(slice);
    Ok(u16::from_le_bytes(arr))
}

fn read_u32(buf: &[u8], off: usize) -> Result<u32, ProtoError> {
    let slice = buf.get(off..off + 4).ok_or(ProtoError::BadLength {
        expected: WIRE_SIZE,
        got: buf.len(),
    })?;
    let mut arr = [0u8; 4];
    arr.copy_from_slice(slice);
    Ok(u32::from_le_bytes(arr))
}

fn read_i32(buf: &[u8], off: usize) -> Result<i32, ProtoError> {
    let slice = buf.get(off..off + 4).ok_or(ProtoError::BadLength {
        expected: WIRE_SIZE,
        got: buf.len(),
    })?;
    let mut arr = [0u8; 4];
    arr.copy_from_slice(slice);
    Ok(i32::from_le_bytes(arr))
}

fn read_u64(buf: &[u8], off: usize) -> Result<u64, ProtoError> {
    let slice = buf.get(off..off + 8).ok_or(ProtoError::BadLength {
        expected: WIRE_SIZE,
        got: buf.len(),
    })?;
    let mut arr = [0u8; 8];
    arr.copy_from_slice(slice);
    Ok(u64::from_le_bytes(arr))
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::{
        fs::File,
        io::{Read, Write},
        os::unix::io::AsFd,
    };

    fn make_pipe() -> (File, File) {
        let mut fds = [-1; 2];
        // SAFETY: `fds` is a valid 2-int buffer; kernel creates pipe descriptors on success.
        let rc = unsafe { libc::pipe2(fds.as_mut_ptr(), libc::O_CLOEXEC) };
        assert_eq!(rc, 0, "pipe2 failed");
        // SAFETY: `pipe2` returned valid open read/write fds.
        unsafe { (File::from_raw_fd(fds[0]), File::from_raw_fd(fds[1])) }
    }

    fn make_memfd(size: usize) -> File {
        let name = b"ahb_proto_test\0";
        // SAFETY: `name` is NUL-terminated; `SYS_memfd_create` returns a new memfd on Linux.
        let fd = unsafe {
            libc::syscall(
                libc::SYS_memfd_create,
                name.as_ptr().cast::<libc::c_char>(),
                libc::MFD_CLOEXEC as libc::c_uint,
            )
        };
        assert!(fd >= 0, "memfd_create failed");
        // SAFETY: `fd` is a valid open file descriptor from `memfd_create`.
        let f = unsafe { File::from_raw_fd(fd as RawFd) };
        f.set_len(size as u64).expect("ftruncate memfd");
        f
    }

    #[test]
    fn roundtrip_all_opcodes() {
        let samples = [
            AhbMsg {
                opcode: Opcode::Hello,
                req_id: 1,
                surface_id: 0,
                slot_id: DEFAULT_MAX_SLOTS,
                width: 0,
                height: 0,
                stride_bytes: 0,
                drm_fourcc: DRM_FORMAT_ABGR8888,
                drm_modifier: DRM_FORMAT_MOD_LINEAR,
                status: 0,
                flags: 0,
            },
            AhbMsg {
                opcode: Opcode::AllocSlot,
                req_id: 2,
                surface_id: 42,
                slot_id: 0,
                width: 1080,
                height: 2400,
                stride_bytes: 0,
                drm_fourcc: DRM_FORMAT_XBGR8888,
                drm_modifier: DRM_FORMAT_MOD_LINEAR,
                status: 0,
                flags: 0,
            },
            AhbMsg {
                opcode: Opcode::AllocReply,
                req_id: 2,
                surface_id: 42,
                slot_id: 1,
                width: 1080,
                height: 2400,
                stride_bytes: 4352,
                drm_fourcc: DRM_FORMAT_ABGR8888,
                drm_modifier: DRM_FORMAT_MOD_LINEAR,
                status: 0,
                flags: FLAG_HAS_FD,
            },
            AhbMsg {
                opcode: Opcode::Present,
                req_id: 3,
                surface_id: 42,
                slot_id: 1,
                width: 1080,
                height: 2400,
                stride_bytes: 4352,
                drm_fourcc: DRM_FORMAT_ABGR8888,
                drm_modifier: DRM_FORMAT_MOD_LINEAR,
                status: 0,
                flags: FLAG_HAS_FD | FLAG_Y_INVERTED,
            },
            AhbMsg {
                opcode: Opcode::Release,
                req_id: 4,
                surface_id: 42,
                slot_id: 1,
                width: 0,
                height: 0,
                stride_bytes: 0,
                drm_fourcc: 0,
                drm_modifier: 0,
                status: -libc::EBUSY,
                flags: 0,
            },
            AhbMsg {
                opcode: Opcode::FreeSlot,
                req_id: 5,
                surface_id: 42,
                slot_id: 1,
                width: 0,
                height: 0,
                stride_bytes: 0,
                drm_fourcc: 0,
                drm_modifier: 0,
                status: 0,
                flags: 0,
            },
        ];

        for msg in samples {
            let bytes = msg.to_bytes();
            let decoded = AhbMsg::decode(&bytes).expect("valid wire frame must decode");
            assert_eq!(msg, decoded);
            assert_eq!(&bytes[0..4], b"LAHB");
        }
    }

    #[test]
    fn reject_short_or_long_frames() {
        assert!(matches!(
            AhbMsg::decode(&[0u8; 55]),
            Err(ProtoError::BadLength {
                expected: WIRE_SIZE,
                got: 55
            })
        ));
        assert!(matches!(
            AhbMsg::decode(&[0u8; 60]),
            Err(ProtoError::BadLength {
                expected: WIRE_SIZE,
                got: 60
            })
        ));
        assert!(matches!(
            AhbMsg::decode(&[]),
            Err(ProtoError::BadLength {
                expected: WIRE_SIZE,
                got: 0
            })
        ));
    }

    #[test]
    fn reject_bad_magic() {
        let mut bytes = AhbMsg::new(Opcode::Hello, 7).to_bytes();
        bytes[0..4].copy_from_slice(&0xDEAD_BEEFu32.to_le_bytes());
        assert!(matches!(
            AhbMsg::decode(&bytes),
            Err(ProtoError::BadMagic(0xDEAD_BEEF))
        ));
    }

    #[test]
    fn reject_bad_version() {
        let mut bytes = AhbMsg::new(Opcode::Hello, 7).to_bytes();
        bytes[4..6].copy_from_slice(&99u16.to_le_bytes());
        assert!(matches!(
            AhbMsg::decode(&bytes),
            Err(ProtoError::BadVersion(99))
        ));
    }

    #[test]
    fn reject_unknown_opcode() {
        let mut bytes = AhbMsg::new(Opcode::Hello, 7).to_bytes();
        bytes[6..8].copy_from_slice(&77u16.to_le_bytes());
        assert!(matches!(
            AhbMsg::decode(&bytes),
            Err(ProtoError::UnknownOpcode(77))
        ));
    }

    #[test]
    fn reject_wrong_fd_counts() {
        let hello = AhbMsg::new(Opcode::Hello, 1);
        assert!(matches!(
            validate_fds(&hello, 1),
            Err(ProtoError::WrongFdCount {
                opcode: Opcode::Hello,
                got: 1,
                ..
            })
        ));

        let alloc_reply_ok = AhbMsg {
            flags: FLAG_HAS_FD,
            ..AhbMsg::new(Opcode::AllocReply, 2)
        };
        assert!(matches!(
            validate_fds(&alloc_reply_ok, 0),
            Err(ProtoError::WrongFdCount {
                opcode: Opcode::AllocReply,
                got: 0,
                ..
            })
        ));

        let present_flag_mismatch = AhbMsg {
            flags: FLAG_HAS_FD,
            ..AhbMsg::new(Opcode::Present, 3)
        };
        assert!(matches!(
            validate_fds(&present_flag_mismatch, 0),
            Err(ProtoError::WrongFdCount {
                opcode: Opcode::Present,
                got: 0,
                ..
            })
        ));

        let (a, b) = seqpacket_pair().expect("socketpair");
        let (pr, _pw) = make_pipe();
        let bad_payload = AhbMsg::new(Opcode::Hello, 9).to_bytes();
        // Bypass validate_fds on send to verify receiver closes unexpected fds and returns Err.
        send_raw_fds(a.as_fd(), &bad_payload, &[pr.as_fd()]).expect("raw send");
        assert!(matches!(
            recv_msg(b.as_fd()),
            Err(ProtoError::WrongFdCount {
                opcode: Opcode::Hello,
                got: 1,
                ..
            })
        ));
    }

    #[test]
    fn socketpair_passes_typed_messages_and_fds() {
        let (host, guest) = seqpacket_pair().expect("socketpair");

        // 1. Hello (no fd)
        let hello = AhbMsg {
            slot_id: DEFAULT_MAX_SLOTS,
            drm_fourcc: DRM_FORMAT_ABGR8888,
            ..AhbMsg::new(Opcode::Hello, 10)
        };
        send_msg(guest.as_fd(), &hello, &[]).expect("send hello");
        let (got_hello, fds) = recv_msg(host.as_fd()).expect("recv hello");
        assert_eq!(got_hello, hello);
        assert!(fds.is_empty());

        // 2. AllocReply carrying a memfd (simulating host dmabuf export)
        let mfd = make_memfd(4096);
        let reply = AhbMsg {
            surface_id: 7,
            slot_id: 0,
            width: 64,
            height: 64,
            stride_bytes: 256,
            drm_fourcc: DRM_FORMAT_ABGR8888,
            flags: FLAG_HAS_FD,
            ..AhbMsg::new(Opcode::AllocReply, 11)
        };
        send_msg(host.as_fd(), &reply, &[mfd.as_fd()]).expect("send alloc reply");
        let (got_reply, mut reply_fds) = recv_msg(guest.as_fd()).expect("recv alloc reply");
        assert_eq!(got_reply, reply);
        assert_eq!(reply_fds.len(), 1);

        // Write via original memfd and read back via the received fd.
        let mut orig = mfd;
        orig.write_all(b"LODOS-AHB-ZERO-COPY").expect("write memfd");
        let mut rx_file = File::from(reply_fds.pop().expect("one fd"));
        let mut buf = [0u8; 19];
        use std::io::Seek;
        rx_file.seek(std::io::SeekFrom::Start(0)).expect("seek");
        rx_file.read_exact(&mut buf).expect("read memfd");
        assert_eq!(&buf, b"LODOS-AHB-ZERO-COPY");
    }

    #[test]
    fn socketpair_passes_two_fds_same_underlying_files() {
        let (tx, rx) = seqpacket_pair().expect("socketpair");
        let mfd = make_memfd(256);
        let (pipe_r, mut pipe_w) = make_pipe();

        let raw_msg = AhbMsg::new(Opcode::Present, 99).to_bytes();
        send_raw_fds(tx.as_fd(), &raw_msg, &[mfd.as_fd(), pipe_r.as_fd()]).expect("send 2 fds");
        drop(pipe_r);

        let (n, mut got_fds) = recv_raw_fds(rx.as_fd(), &mut [0u8; WIRE_SIZE]).expect("recv 2 fds");
        assert_eq!(n, WIRE_SIZE);
        assert_eq!(got_fds.len(), 2);

        let mut rx_pipe = File::from(got_fds.pop().expect("pipe fd"));
        let mut rx_memfd = File::from(got_fds.pop().expect("memfd fd"));

        let mut orig_memfd = mfd;
        orig_memfd
            .write_all(b"MEMFD-TWO-FD-CHECK")
            .expect("write orig memfd");
        let mut mbuf = [0u8; 18];
        use std::io::Seek;
        rx_memfd
            .seek(std::io::SeekFrom::Start(0))
            .expect("seek memfd");
        rx_memfd.read_exact(&mut mbuf).expect("read rx memfd");
        assert_eq!(&mbuf, b"MEMFD-TWO-FD-CHECK");

        pipe_w.write_all(b"PIPE-OK").expect("write pipe");
        let mut pbuf = [0u8; 7];
        rx_pipe.read_exact(&mut pbuf).expect("read rx pipe");
        assert_eq!(&pbuf, b"PIPE-OK");
    }

    #[test]
    fn recv_returns_eof_on_closed_peer_and_frees_slots_cleanly() {
        let (a, b) = seqpacket_pair().expect("socketpair");
        drop(a);
        assert!(matches!(recv_msg(b.as_fd()), Err(ProtoError::Eof)));
    }

    fn fixtures_dir() -> std::path::PathBuf {
        if let Some(dir) = option_env!("CARGO_MANIFEST_DIR") {
            let p = std::path::PathBuf::from(dir).join("../../tests/fixtures/ahb-wsi");
            if p.is_dir() {
                return p;
            }
        }
        let cwd_rel = std::path::PathBuf::from("tests/fixtures/ahb-wsi");
        if cwd_rel.is_dir() {
            return cwd_rel;
        }
        std::path::PathBuf::from("../../tests/fixtures/ahb-wsi")
    }

    fn parse_u32_radix(s: &str) -> u32 {
        if let Some(hex) = s.strip_prefix("0x").or_else(|| s.strip_prefix("0X")) {
            u32::from_str_radix(hex, 16).expect("valid hex u32")
        } else {
            s.parse::<u32>().expect("valid dec u32")
        }
    }

    fn parse_u64_radix(s: &str) -> u64 {
        if let Some(hex) = s.strip_prefix("0x").or_else(|| s.strip_prefix("0X")) {
            u64::from_str_radix(hex, 16).expect("valid hex u64")
        } else {
            s.parse::<u64>().expect("valid dec u64")
        }
    }

    fn parse_hex_fixture(content: &str) -> (String, Vec<u8>) {
        let mut lines = content.lines();
        let header = lines
            .next()
            .expect("fixture header line")
            .trim()
            .to_string();
        let mut bytes = Vec::new();
        for line in lines {
            for tok in line.split_whitespace() {
                bytes.push(u8::from_str_radix(tok, 16).expect("valid hex byte"));
            }
        }
        (header, bytes)
    }

    fn parse_msg_header(header: &str) -> AhbMsg {
        let rest = header.strip_prefix('#').expect("header #").trim();
        let mut parts = rest.split_whitespace();
        let op = match parts.next().expect("opcode token") {
            "HELLO" => Opcode::Hello,
            "ALLOC_SLOT" => Opcode::AllocSlot,
            "ALLOC_REPLY" => Opcode::AllocReply,
            "PRESENT" => Opcode::Present,
            "RELEASE" => Opcode::Release,
            "FREE_SLOT" => Opcode::FreeSlot,
            other => panic!("unexpected op token: {other}"),
        };
        let mut msg = AhbMsg::new(op, 0);
        for kv in parts {
            let (k, v) = kv.split_once('=').expect("key=value pair");
            match k {
                "req_id" => msg.req_id = parse_u32_radix(v),
                "surface_id" => msg.surface_id = parse_u32_radix(v),
                "slot_id" => msg.slot_id = parse_u32_radix(v),
                "width" => msg.width = parse_u32_radix(v),
                "height" => msg.height = parse_u32_radix(v),
                "stride_bytes" => msg.stride_bytes = parse_u32_radix(v),
                "drm_fourcc" => msg.drm_fourcc = parse_u32_radix(v),
                "drm_modifier" => msg.drm_modifier = parse_u64_radix(v),
                "status" => msg.status = v.parse::<i32>().expect("status i32"),
                "flags" => msg.flags = parse_u32_radix(v),
                other => panic!("unexpected field: {other}"),
            }
        }
        msg
    }

    #[test]
    fn golden_valid_vectors_match_byte_for_byte() {
        let dir = fixtures_dir();
        let mut count = 0usize;
        let mut entries: Vec<_> = std::fs::read_dir(&dir)
            .expect("read ahb-wsi fixture dir")
            .map(|e| e.expect("dir entry").path())
            .filter(|p| {
                p.extension().and_then(|s| s.to_str()) == Some("hex")
                    && !p
                        .file_name()
                        .and_then(|s| s.to_str())
                        .unwrap_or("")
                        .starts_with("invalid-")
            })
            .collect();
        entries.sort();
        assert!(
            entries.len() >= 6,
            "expected >= 6 valid vectors, got {}",
            entries.len()
        );
        for path in entries {
            let content = std::fs::read_to_string(&path).expect("read fixture");
            let (header, bytes) = parse_hex_fixture(&content);
            let msg = parse_msg_header(&header);
            assert_eq!(
                msg.to_bytes().as_slice(),
                bytes.as_slice(),
                "encode mismatch in {path:?}"
            );
            assert_eq!(
                AhbMsg::decode(&bytes).expect("decode"),
                msg,
                "decode mismatch in {path:?}"
            );
            count += 1;
        }
        assert!(count >= 6);
    }

    #[test]
    fn golden_invalid_vectors_rejected() {
        let dir = fixtures_dir();
        let mut entries: Vec<_> = std::fs::read_dir(&dir)
            .expect("read ahb-wsi fixture dir")
            .map(|e| e.expect("dir entry").path())
            .filter(|p| {
                p.extension().and_then(|s| s.to_str()) == Some("hex")
                    && p.file_name()
                        .and_then(|s| s.to_str())
                        .unwrap_or("")
                        .starts_with("invalid-")
            })
            .collect();
        entries.sort();
        assert!(
            entries.len() >= 3,
            "expected >= 3 invalid vectors, got {}",
            entries.len()
        );
        for path in entries {
            let content = std::fs::read_to_string(&path).expect("read invalid fixture");
            let (_header, bytes) = parse_hex_fixture(&content);
            assert!(AhbMsg::decode(&bytes).is_err(), "expected Err for {path:?}");
        }
    }
}
