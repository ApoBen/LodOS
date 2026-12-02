// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
//! Host-side per-connection AHB-WSI protocol state machine (`docs/design/wsi-ahb-export.md`,
//! step T220-4 prep). Combines `ahb_proto` (`SOCK_SEQPACKET` + `SCM_RIGHTS`) with `ahb_pool`.

#![cfg(unix)]

use std::{
    fmt,
    os::unix::io::{AsFd, BorrowedFd, OwnedFd},
};

use crate::{
    ahb_pool::{AllocatedBuffer, BufferAllocator, MultiSurfacePool, PoolError, DEFAULT_MAX_SLOTS},
    ahb_proto::{
        recv_msg, send_msg, seqpacket_pair, AhbMsg, Opcode, ProtoError, DRM_FORMAT_ABGR8888,
        DRM_FORMAT_MOD_LINEAR, DRM_FORMAT_XBGR8888, FLAG_HAS_FD,
    },
};

/// Presented guest buffer handed to a host [`PresentSink`] for composition.
#[derive(Debug)]
pub struct PresentedFrame<'a> {
    pub surface_id: u32,
    pub slot_id: u32,
    pub buffer: &'a AllocatedBuffer,
    pub acquire_fence: Option<OwnedFd>,
    pub flags: u32,
}

/// Sink that consumes a presented slot (e.g. GL texture import + SurfaceView draw)
/// and returns an optional `release_fence` fd once sampling work is submitted.
pub trait PresentSink {
    fn present(&mut self, frame: PresentedFrame<'_>) -> Result<Option<OwnedFd>, i32>;
}

/// Errors returned by [`AhbConnection::handle`] and [`serve`].
#[derive(Debug)]
pub enum ServerError {
    Proto(ProtoError),
    Pool(PoolError),
    UnexpectedOpcode(Opcode),
    TooManyFds(usize),
}

impl fmt::Display for ServerError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Proto(e) => write!(f, "protocol error: {e}"),
            Self::Pool(e) => write!(f, "pool error: {e}"),
            Self::UnexpectedOpcode(op) => write!(f, "unexpected client opcode: {op:?}"),
            Self::TooManyFds(n) => write!(f, "too many fds on message: {n}"),
        }
    }
}

impl std::error::Error for ServerError {}

impl From<ProtoError> for ServerError {
    fn from(e: ProtoError) -> Self {
        Self::Proto(e)
    }
}

impl From<PoolError> for ServerError {
    fn from(e: PoolError) -> Self {
        Self::Pool(e)
    }
}

fn pool_err_to_errno(err: &PoolError) -> i32 {
    match err {
        PoolError::InvalidDimensions { .. } | PoolError::IllegalTransition { .. } => libc::EINVAL,
        PoolError::PoolFull { .. } => libc::ENOSPC,
        PoolError::UnknownSlot(_) => libc::ENOENT,
        PoolError::AllocFailed(e) => e.raw_os_error().unwrap_or(libc::ENOMEM),
    }
}

/// Per-connection host protocol handler owning [`MultiSurfacePool`] state.
pub struct AhbConnection<A: BufferAllocator, S: PresentSink> {
    allocator: A,
    sink: S,
    pools: MultiSurfacePool,
    max_slots: u32,
    hello_seen: bool,
}

impl<A: BufferAllocator, S: PresentSink> AhbConnection<A, S> {
    /// Creates a new connection handler with `max_slots` per-surface limit.
    pub fn new(allocator: A, sink: S, max_slots: u32) -> Self {
        let clamped = max_slots.clamp(1, 8);
        Self {
            allocator,
            sink,
            pools: MultiSurfacePool::new(clamped as usize),
            max_slots: clamped,
            hello_seen: false,
        }
    }

    pub fn with_defaults(allocator: A, sink: S) -> Self {
        Self::new(allocator, sink, DEFAULT_MAX_SLOTS as u32)
    }

    pub fn sink(&self) -> &S {
        &self.sink
    }

    pub fn sink_mut(&mut self) -> &mut S {
        &mut self.sink
    }

    pub fn hello_seen(&self) -> bool {
        self.hello_seen
    }

    pub fn surface_count(&self) -> usize {
        self.pools.surface_count()
    }

    /// Processes a single incoming client message and returns `(reply_msg, reply_fds)` items.
    pub fn handle(
        &mut self,
        msg: AhbMsg,
        mut fds: Vec<OwnedFd>,
    ) -> Result<Vec<(AhbMsg, Vec<OwnedFd>)>, ServerError> {
        match msg.opcode {
            Opcode::Hello => {
                if !fds.is_empty() {
                    return Err(ServerError::TooManyFds(fds.len()));
                }
                let requested = if msg.slot_id == 0 {
                    self.max_slots
                } else {
                    msg.slot_id
                };
                let negotiated = requested.min(self.max_slots);
                self.hello_seen = true;
                let mut reply = AhbMsg::new(Opcode::Hello, msg.req_id);
                reply.slot_id = negotiated;
                reply.drm_fourcc = DRM_FORMAT_ABGR8888;
                reply.drm_modifier = DRM_FORMAT_MOD_LINEAR;
                reply.status = 0;
                Ok(vec![(reply, Vec::new())])
            }
            Opcode::AllocSlot => {
                if !fds.is_empty() {
                    return Err(ServerError::TooManyFds(fds.len()));
                }
                let mut reply = AhbMsg::new(Opcode::AllocReply, msg.req_id);
                reply.surface_id = msg.surface_id;
                reply.width = msg.width;
                reply.height = msg.height;

                if !self.hello_seen {
                    reply.status = -libc::EPROTO;
                    return Ok(vec![(reply, Vec::new())]);
                }

                let fourcc = if msg.drm_fourcc == 0 {
                    DRM_FORMAT_ABGR8888
                } else if msg.drm_fourcc == DRM_FORMAT_ABGR8888
                    || msg.drm_fourcc == DRM_FORMAT_XBGR8888
                {
                    msg.drm_fourcc
                } else {
                    reply.status = -libc::EINVAL;
                    return Ok(vec![(reply, Vec::new())]);
                };

                let pool = self.pools.pool_mut(msg.surface_id);
                match pool.alloc_slot(&mut self.allocator, msg.width, msg.height, fourcc, 0) {
                    Ok((slot_id, buf)) => match buf.try_clone_fd() {
                        Ok(dup_fd) => {
                            reply.slot_id = slot_id;
                            reply.stride_bytes = buf.stride_bytes;
                            reply.drm_fourcc = buf.format;
                            reply.drm_modifier = buf.modifier;
                            reply.status = 0;
                            reply.flags = FLAG_HAS_FD;
                            Ok(vec![(reply, vec![dup_fd])])
                        }
                        Err(e) => {
                            let _ = pool.free_slot(slot_id);
                            reply.status = -e.raw_os_error().unwrap_or(libc::EMFILE);
                            Ok(vec![(reply, Vec::new())])
                        }
                    },
                    Err(e) => {
                        reply.status = -pool_err_to_errno(&e);
                        Ok(vec![(reply, Vec::new())])
                    }
                }
            }
            Opcode::Present => {
                if fds.len() > 1 {
                    return Err(ServerError::TooManyFds(fds.len()));
                }
                let acquire_fence = fds.pop();
                let mut reply = AhbMsg::new(Opcode::Release, msg.req_id);
                reply.surface_id = msg.surface_id;
                reply.slot_id = msg.slot_id;

                let Some(pool) = self.pools.get_mut(msg.surface_id) else {
                    reply.status = -libc::ENOENT;
                    return Ok(vec![(reply, Vec::new())]);
                };

                if let Err(e) = pool.present(msg.slot_id, acquire_fence) {
                    reply.status = -pool_err_to_errno(&e);
                    return Ok(vec![(reply, Vec::new())]);
                }

                let (buf, acq_fence) = match pool.begin_sampling(msg.slot_id) {
                    Ok(v) => v,
                    Err(e) => {
                        reply.status = -pool_err_to_errno(&e);
                        return Ok(vec![(reply, Vec::new())]);
                    }
                };

                let sink_res = self.sink.present(PresentedFrame {
                    surface_id: msg.surface_id,
                    slot_id: msg.slot_id,
                    buffer: buf,
                    acquire_fence: acq_fence,
                    flags: msg.flags,
                });

                match sink_res {
                    Ok(rel_fence) => {
                        pool.finish_sampling(msg.slot_id, rel_fence)?;
                        let rel_fd = pool.acquire_released(msg.slot_id)?;
                        reply.status = 0;
                        if let Some(fd) = rel_fd {
                            reply.flags = FLAG_HAS_FD;
                            Ok(vec![(reply, vec![fd])])
                        } else {
                            Ok(vec![(reply, Vec::new())])
                        }
                    }
                    Err(errno_val) => {
                        let _ = pool.finish_sampling(msg.slot_id, None);
                        let _ = pool.acquire_released(msg.slot_id);
                        reply.status = if errno_val < 0 {
                            errno_val
                        } else {
                            -errno_val.max(1)
                        };
                        Ok(vec![(reply, Vec::new())])
                    }
                }
            }
            Opcode::FreeSlot => {
                if !fds.is_empty() {
                    return Err(ServerError::TooManyFds(fds.len()));
                }
                if let Some(pool) = self.pools.get_mut(msg.surface_id) {
                    pool.free_slot(msg.slot_id)?;
                    if pool.active_count() == 0 {
                        self.pools.remove_surface(msg.surface_id);
                    }
                    Ok(Vec::new())
                } else {
                    Err(ServerError::Pool(PoolError::UnknownSlot(msg.slot_id)))
                }
            }
            other @ (Opcode::AllocReply | Opcode::Release) => {
                Err(ServerError::UnexpectedOpcode(other))
            }
        }
    }
}

/// Runs a blocking `SOCK_SEQPACKET` server loop on `sock` until clean EOF or protocol error.
///
/// All surface pools and backing descriptors held by `conn` are dropped cleanly when `conn` drops
/// or slots are freed.
pub fn serve<A: BufferAllocator, S: PresentSink>(
    sock: BorrowedFd<'_>,
    conn: &mut AhbConnection<A, S>,
) -> Result<(), ServerError> {
    loop {
        let (msg, fds) = match recv_msg(sock) {
            Ok(v) => v,
            Err(ProtoError::Eof) => return Ok(()),
            Err(e) => return Err(ServerError::Proto(e)),
        };

        let replies = conn.handle(msg, fds)?;
        for (reply, rfds) in replies {
            let borrowed: Vec<BorrowedFd<'_>> = rfds.iter().map(|fd| fd.as_fd()).collect();
            send_msg(sock, &reply, &borrowed)?;
        }
    }
}

/// Helper re-exported for tests/callers wiring connected local endpoints.
pub fn create_seqpacket_pair() -> std::io::Result<(
    std::os::unix::net::UnixStream,
    std::os::unix::net::UnixStream,
)> {
    seqpacket_pair()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::ahb_pool::MemfdAllocator;
    use crate::ahb_proto::{self, MAGIC, VERSION, WIRE_SIZE};
    use std::{
        fs::File,
        io::{Read, Seek, SeekFrom, Write},
        os::unix::io::{AsRawFd, FromRawFd},
        thread,
    };

    #[derive(Default)]
    struct RecordingSink {
        seen_slots: Vec<u32>,
        seen_first_bytes: Vec<Vec<u8>>,
        had_acquire_fence: Vec<bool>,
        emit_release_fence: bool,
        fail_with_errno: Option<i32>,
    }

    fn pipe_pair() -> (OwnedFd, OwnedFd) {
        let mut fds = [-1; 2];
        // SAFETY: valid 2-int buffer for `pipe2`.
        let rc = unsafe { libc::pipe2(fds.as_mut_ptr(), libc::O_CLOEXEC) };
        assert_eq!(rc, 0, "pipe2 failed");
        // SAFETY: `pipe2` returned open read & write descriptors.
        unsafe { (OwnedFd::from_raw_fd(fds[0]), OwnedFd::from_raw_fd(fds[1])) }
    }

    impl PresentSink for RecordingSink {
        fn present(&mut self, frame: PresentedFrame<'_>) -> Result<Option<OwnedFd>, i32> {
            self.seen_slots.push(frame.slot_id);
            self.had_acquire_fence.push(frame.acquire_fence.is_some());
            if let Some(fence) = frame.acquire_fence {
                let mut f = File::from(fence);
                let mut marker = [0u8; 3];
                if f.read_exact(&mut marker).is_ok() {
                    assert_eq!(&marker, b"ACQ");
                }
            }
            let dup = frame.buffer.try_clone_fd().map_err(|_| libc::EIO)?;
            let mut mf = File::from(dup);
            mf.seek(SeekFrom::Start(0)).map_err(|_| libc::EIO)?;
            let mut head = [0u8; 8];
            mf.read_exact(&mut head).map_err(|_| libc::EIO)?;
            self.seen_first_bytes.push(head.to_vec());

            if let Some(err) = self.fail_with_errno {
                return Err(err);
            }
            if self.emit_release_fence {
                let (r, w) = pipe_pair();
                let mut wf = File::from(w);
                wf.write_all(b"REL").map_err(|_| libc::EIO)?;
                return Ok(Some(r));
            }
            Ok(None)
        }
    }

    #[test]
    fn hello_negotiates_max_slots() {
        let mut conn = AhbConnection::with_defaults(MemfdAllocator, RecordingSink::default());
        let mut hello = AhbMsg::new(Opcode::Hello, 1);
        hello.slot_id = 6;
        let replies = conn.handle(hello, Vec::new()).expect("hello");
        assert_eq!(replies.len(), 1);
        assert_eq!(replies[0].0.opcode, Opcode::Hello);
        assert_eq!(replies[0].0.slot_id, 3);
        assert_eq!(replies[0].0.status, 0);
        assert!(conn.hello_seen());
    }

    #[test]
    fn handle_alloc_before_hello_reports_eproto() {
        let mut conn = AhbConnection::with_defaults(MemfdAllocator, RecordingSink::default());
        let mut alloc = AhbMsg::new(Opcode::AllocSlot, 2);
        alloc.surface_id = 1;
        alloc.width = 64;
        alloc.height = 64;
        alloc.drm_fourcc = DRM_FORMAT_ABGR8888;
        let replies = conn.handle(alloc, Vec::new()).expect("handle");
        assert_eq!(replies[0].0.opcode, Opcode::AllocReply);
        assert_eq!(replies[0].0.status, -libc::EPROTO);
        assert!(replies[0].1.is_empty());
    }

    #[test]
    fn handle_present_before_alloc_returns_error_reply_and_survives() {
        let mut conn = AhbConnection::with_defaults(MemfdAllocator, RecordingSink::default());
        conn.handle(AhbMsg::new(Opcode::Hello, 1), Vec::new())
            .expect("hello");

        let mut present = AhbMsg::new(Opcode::Present, 2);
        present.surface_id = 99;
        present.slot_id = 0;
        let replies = conn.handle(present, Vec::new()).expect("present");
        assert_eq!(replies.len(), 1);
        assert_eq!(replies[0].0.opcode, Opcode::Release);
        assert_eq!(replies[0].0.status, -libc::ENOENT);

        // Connection still works for subsequent valid alloc.
        let mut alloc = AhbMsg::new(Opcode::AllocSlot, 3);
        alloc.surface_id = 99;
        alloc.width = 32;
        alloc.height = 32;
        alloc.drm_fourcc = DRM_FORMAT_ABGR8888;
        let ok = conn
            .handle(alloc, Vec::new())
            .expect("valid alloc after error");
        assert_eq!(ok[0].0.status, 0);
        assert_eq!(ok[0].1.len(), 1);
    }

    #[test]
    fn socketpair_full_session_alloc3_present3_with_fences_and_free() {
        let (host_sock, guest_sock) = create_seqpacket_pair().expect("seqpacket_pair");
        let sink = RecordingSink {
            emit_release_fence: true,
            ..RecordingSink::default()
        };
        let mut conn = AhbConnection::with_defaults(MemfdAllocator, sink);

        let srv = thread::spawn(move || serve(host_sock.as_fd(), &mut conn).map(|_| conn));

        // 1. Hello
        let hello = AhbMsg::new(Opcode::Hello, 1);
        send_msg(guest_sock.as_fd(), &hello, &[]).expect("send hello");
        let (hello_rep, fds) = recv_msg(guest_sock.as_fd()).expect("recv hello");
        assert_eq!(hello_rep.slot_id, 3);
        assert!(fds.is_empty());

        // 2. Alloc 3 slots
        let mut slot_files: Vec<File> = Vec::new();
        for i in 0..3u32 {
            let mut alloc = AhbMsg::new(Opcode::AllocSlot, 10 + i);
            alloc.surface_id = 7;
            alloc.width = 16;
            alloc.height = 16;
            alloc.drm_fourcc = DRM_FORMAT_ABGR8888;
            send_msg(guest_sock.as_fd(), &alloc, &[]).expect("send alloc");
            let (rep, mut rfds) = recv_msg(guest_sock.as_fd()).expect("recv alloc");
            assert_eq!(rep.status, 0);
            assert_eq!(rep.slot_id, i);
            assert_eq!(rfds.len(), 1);
            slot_files.push(File::from(rfds.pop().expect("slot fd")));
        }

        // 3. Present each slot with pipe acquire fence & payload, expect OP_RELEASE + release fence
        for (i, f) in slot_files.iter_mut().enumerate() {
            f.seek(SeekFrom::Start(0)).expect("seek");
            let pat = format!("FRAME-{i:02}");
            f.write_all(pat.as_bytes()).expect("write frame");

            let (acq_r, acq_w) = pipe_pair();
            let mut wf = File::from(acq_w);
            wf.write_all(b"ACQ").expect("write acq fence");

            let mut pres = AhbMsg::new(Opcode::Present, 100 + i as u32);
            pres.surface_id = 7;
            pres.slot_id = i as u32;
            pres.flags = FLAG_HAS_FD;
            send_msg(guest_sock.as_fd(), &pres, &[acq_r.as_fd()]).expect("send present");

            let (rel, mut rel_fds) = recv_msg(guest_sock.as_fd()).expect("recv release");
            assert_eq!(rel.opcode, Opcode::Release);
            assert_eq!(rel.status, 0);
            assert_eq!(rel.slot_id, i as u32);
            assert_eq!(rel_fds.len(), 1);
            let mut rf = File::from(rel_fds.pop().expect("rel fd"));
            let mut tag = [0u8; 3];
            rf.read_exact(&mut tag).expect("read release fence");
            assert_eq!(&tag, b"REL");
        }

        // 4. Free all 3 slots and disconnect
        drop(slot_files);
        for i in 0..3u32 {
            let mut free = AhbMsg::new(Opcode::FreeSlot, 200 + i);
            free.surface_id = 7;
            free.slot_id = i;
            send_msg(guest_sock.as_fd(), &free, &[]).expect("send free");
        }
        drop(guest_sock);

        let finished_conn = srv
            .join()
            .expect("server thread")
            .expect("serve clean exit");
        assert_eq!(finished_conn.surface_count(), 0);
        assert_eq!(finished_conn.sink().seen_slots, vec![0, 1, 2]);
        assert_eq!(
            finished_conn.sink().had_acquire_fence,
            vec![true, true, true]
        );
        assert_eq!(
            finished_conn.sink().seen_first_bytes,
            vec![
                b"FRAME-00".to_vec(),
                b"FRAME-01".to_vec(),
                b"FRAME-02".to_vec()
            ]
        );
    }

    #[test]
    fn socketpair_bad_version_returns_proto_error_without_panic() {
        let (host_sock, guest_sock) = create_seqpacket_pair().expect("pair");
        let mut conn = AhbConnection::with_defaults(MemfdAllocator, RecordingSink::default());

        let srv = thread::spawn(move || serve(host_sock.as_fd(), &mut conn));

        let mut raw = [0u8; WIRE_SIZE];
        raw[0..4].copy_from_slice(&MAGIC.to_le_bytes());
        raw[4..6].copy_from_slice(&(VERSION + 5).to_le_bytes());
        raw[6..8].copy_from_slice(&(Opcode::Hello as u16).to_le_bytes());
        // SAFETY: `guest_sock` is a valid open SOCK_SEQPACKET fd; `raw` is 56 valid bytes.
        let rc = unsafe { libc::send(guest_sock.as_raw_fd(), raw.as_ptr().cast(), raw.len(), 0) };
        assert_eq!(rc as usize, WIRE_SIZE);

        let res = srv.join().expect("server thread must not panic");
        assert!(matches!(
            res,
            Err(ServerError::Proto(ProtoError::BadVersion(_)))
        ));
    }

    #[test]
    fn socketpair_wrong_fd_count_rejected_cleanly() {
        let (host_sock, guest_sock) = create_seqpacket_pair().expect("pair");
        let mut conn = AhbConnection::with_defaults(MemfdAllocator, RecordingSink::default());
        let srv = thread::spawn(move || serve(host_sock.as_fd(), &mut conn));

        // Craft raw OP_HELLO carrying a spurious pipe fd via CMSG.
        let (_pr, pw) = pipe_pair();
        let bytes = AhbMsg::new(Opcode::Hello, 1).to_bytes();
        // SAFETY: `CMSG_SPACE` for 1 raw fd computes exact control buffer capacity.
        const CAP: usize = unsafe { libc::CMSG_SPACE(std::mem::size_of::<i32>() as u32) as usize };
        // SAFETY: Send a 1-fd SCM_RIGHTS message bypassing ahb_proto::send_msg validation.
        unsafe {
            let mut iov = libc::iovec {
                iov_base: bytes.as_ptr() as *mut libc::c_void,
                iov_len: bytes.len(),
            };
            #[repr(C)]
            union U {
                b: [u8; CAP],
                a: libc::cmsghdr,
            }
            let mut u = U { b: [0u8; CAP] };
            let mut hdr: libc::msghdr = std::mem::zeroed();
            hdr.msg_iov = &mut iov;
            hdr.msg_iovlen = 1;
            hdr.msg_control = u.b.as_mut_ptr().cast();
            hdr.msg_controllen = std::mem::size_of_val(&u.b) as _;
            let cmsg = libc::CMSG_FIRSTHDR(&hdr);
            (*cmsg).cmsg_level = libc::SOL_SOCKET;
            (*cmsg).cmsg_type = libc::SCM_RIGHTS;
            (*cmsg).cmsg_len = libc::CMSG_LEN(std::mem::size_of::<i32>() as u32) as _;
            let raw_fd = pw.as_fd().as_raw_fd();
            std::ptr::copy_nonoverlapping(
                &raw_fd as *const i32 as *const u8,
                libc::CMSG_DATA(cmsg),
                4,
            );
            let sent = libc::sendmsg(guest_sock.as_raw_fd(), &hdr, 0);
            assert_eq!(sent as usize, WIRE_SIZE);
        }

        let res = srv.join().expect("server thread must not panic");
        assert!(matches!(
            res,
            Err(ServerError::Proto(ProtoError::WrongFdCount { .. }))
        ));
        let _ = ahb_proto::VERSION;
    }

    #[test]
    fn sink_error_maps_to_negative_release_status() {
        let sink = RecordingSink {
            fail_with_errno: Some(-libc::EAGAIN),
            ..RecordingSink::default()
        };
        let mut conn = AhbConnection::with_defaults(MemfdAllocator, sink);
        conn.handle(AhbMsg::new(Opcode::Hello, 1), Vec::new())
            .expect("hello");
        let mut alloc = AhbMsg::new(Opcode::AllocSlot, 2);
        alloc.surface_id = 3;
        alloc.width = 16;
        alloc.height = 16;
        alloc.drm_fourcc = DRM_FORMAT_ABGR8888;
        let mut r = conn.handle(alloc, Vec::new()).expect("alloc");
        let mut mf = File::from(r.pop().expect("reply").1.pop().expect("fd"));
        mf.write_all(&[1u8; 8]).expect("write");

        let mut pres = AhbMsg::new(Opcode::Present, 3);
        pres.surface_id = 3;
        pres.slot_id = 0;
        let rep = conn.handle(pres, Vec::new()).expect("present");
        assert_eq!(rep[0].0.status, -libc::EAGAIN);
    }
}
