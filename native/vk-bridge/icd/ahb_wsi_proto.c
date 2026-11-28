// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
/* C11 implementation of AHB-WSI wire protocol + SCM_RIGHTS fd passing (zero hot-path alloc). */
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include "ahb_wsi_proto.h"

#include <errno.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>

static void put_u16_le(uint8_t *p, uint16_t v) {
    p[0] = (uint8_t)(v & 0xffu);
    p[1] = (uint8_t)((v >> 8) & 0xffu);
}

static void put_u32_le(uint8_t *p, uint32_t v) {
    p[0] = (uint8_t)(v & 0xffu);
    p[1] = (uint8_t)((v >> 8) & 0xffu);
    p[2] = (uint8_t)((v >> 16) & 0xffu);
    p[3] = (uint8_t)((v >> 24) & 0xffu);
}

static void put_u64_le(uint8_t *p, uint64_t v) {
    put_u32_le(p, (uint32_t)(v & 0xffffffffull));
    put_u32_le(p + 4, (uint32_t)(v >> 32));
}

static uint16_t get_u16_le(const uint8_t *p) {
    return (uint16_t)((uint16_t)p[0] | ((uint16_t)p[1] << 8));
}

static uint32_t get_u32_le(const uint8_t *p) {
    return (uint32_t)p[0]
         | ((uint32_t)p[1] << 8)
         | ((uint32_t)p[2] << 16)
         | ((uint32_t)p[3] << 24);
}

static uint64_t get_u64_le(const uint8_t *p) {
    return (uint64_t)get_u32_le(p) | ((uint64_t)get_u32_le(p + 4) << 32);
}

int ahb_wsi_opcode_valid(uint16_t opcode) {
    return (opcode >= AHB_OP_HELLO && opcode <= AHB_OP_FREE_SLOT) ? 0 : -EPROTO;
}

int ahb_wsi_validate_fds(const struct lodos_ahb_msg *msg, int nfds) {
    if (!msg || nfds < 0 || nfds > AHB_WSI_MAX_FDS) return -EINVAL;
    int has_fd_flag = (msg->flags & AHB_WSI_FLAG_HAS_FD) != 0;
    switch (msg->opcode) {
    case AHB_OP_HELLO:
    case AHB_OP_ALLOC_SLOT:
    case AHB_OP_FREE_SLOT:
        return (nfds == 0 && !has_fd_flag) ? 0 : -EINVAL;
    case AHB_OP_ALLOC_REPLY:
        if (msg->status == 0) {
            return (nfds == 1) ? 0 : -EINVAL;
        }
        return (nfds == 0 && !has_fd_flag) ? 0 : -EINVAL;
    case AHB_OP_PRESENT:
    case AHB_OP_RELEASE:
        if (nfds > 1) return -EINVAL;
        if (has_fd_flag && nfds != 1) return -EINVAL;
        if (!has_fd_flag && nfds != 0) return -EINVAL;
        return 0;
    default:
        return -EPROTO;
    }
}

int ahb_wsi_msg_encode(const struct lodos_ahb_msg *msg, uint8_t out[AHB_WSI_WIRE_SIZE]) {
    if (!msg || !out) return -EINVAL;
    if (ahb_wsi_opcode_valid(msg->opcode) != 0) return -EPROTO;

    put_u32_le(out + 0, AHB_WSI_MAGIC);
    put_u16_le(out + 4, AHB_WSI_VERSION);
    put_u16_le(out + 6, msg->opcode);
    put_u32_le(out + 8, msg->req_id);
    put_u32_le(out + 12, msg->surface_id);
    put_u32_le(out + 16, msg->slot_id);
    put_u32_le(out + 20, msg->width);
    put_u32_le(out + 24, msg->height);
    put_u32_le(out + 28, msg->stride_bytes);
    put_u32_le(out + 32, msg->drm_fourcc);
    put_u32_le(out + 36, 0u);
    put_u64_le(out + 40, msg->drm_modifier);
    put_u32_le(out + 48, (uint32_t)msg->status);
    put_u32_le(out + 52, msg->flags);
    return 0;
}

int ahb_wsi_msg_decode(const uint8_t *buf, size_t len, struct lodos_ahb_msg *out) {
    if (!buf || !out || len != AHB_WSI_WIRE_SIZE) return -EINVAL;

    uint32_t magic = get_u32_le(buf + 0);
    if (magic != AHB_WSI_MAGIC) return -EPROTO;

    uint16_t version = get_u16_le(buf + 4);
    if (version != AHB_WSI_VERSION) return -EPROTONOSUPPORT;

    uint16_t opcode = get_u16_le(buf + 6);
    if (ahb_wsi_opcode_valid(opcode) != 0) return -EPROTO;

    struct lodos_ahb_msg msg = {0};
    msg.magic = magic;
    msg.version = version;
    msg.opcode = opcode;
    msg.req_id = get_u32_le(buf + 8);
    msg.surface_id = get_u32_le(buf + 12);
    msg.slot_id = get_u32_le(buf + 16);
    msg.width = get_u32_le(buf + 20);
    msg.height = get_u32_le(buf + 24);
    msg.stride_bytes = get_u32_le(buf + 28);
    msg.drm_fourcc = get_u32_le(buf + 32);
    msg.reserved = 0u;
    msg.drm_modifier = get_u64_le(buf + 40);
    msg.status = (int32_t)get_u32_le(buf + 48);
    msg.flags = get_u32_le(buf + 52);

    *out = msg;
    return 0;
}

int ahb_wsi_seqpacket_pair(int sv[2]) {
    if (!sv) return -EINVAL;
    return socketpair(AF_UNIX, SOCK_SEQPACKET | SOCK_CLOEXEC, 0, sv) < 0 ? -errno : 0;
}

int ahb_wsi_send_raw(int sock, const void *buf, size_t len, const int *fds, int nfds) {
    if (nfds < 0 || nfds > AHB_WSI_MAX_FDS) return -EINVAL;
    if (nfds > 0 && !fds) return -EINVAL;

    uint8_t dummy = 0;
    struct iovec iov = {
        .iov_base = (len > 0 && buf) ? (void *)buf : &dummy,
        .iov_len = len > 0 ? len : 1u,
    };
    union {
        char buf[CMSG_SPACE(sizeof(int) * AHB_WSI_MAX_FDS)];
        struct cmsghdr align;
    } ctrl;

    struct msghdr hdr;
    memset(&hdr, 0, sizeof(hdr));
    hdr.msg_iov = &iov;
    hdr.msg_iovlen = 1;

    if (nfds > 0) {
        memset(&ctrl, 0, sizeof(ctrl));
        hdr.msg_control = ctrl.buf;
        hdr.msg_controllen = CMSG_SPACE(sizeof(int) * (size_t)nfds);
        struct cmsghdr *cmsg = CMSG_FIRSTHDR(&hdr);
        if (!cmsg) return -EINVAL;
        cmsg->cmsg_level = SOL_SOCKET;
        cmsg->cmsg_type = SCM_RIGHTS;
        cmsg->cmsg_len = CMSG_LEN(sizeof(int) * (size_t)nfds);
        memcpy(CMSG_DATA(cmsg), fds, sizeof(int) * (size_t)nfds);
    }

    ssize_t n;
    do {
        n = sendmsg(sock, &hdr, MSG_NOSIGNAL);
    } while (n < 0 && errno == EINTR);

    if (n < 0) return -errno;
    return ((size_t)n == iov.iov_len) ? 0 : -EIO;
}

static void close_fd_array(int *fds, int count) {
    for (int i = 0; i < count; i++) {
        if (fds[i] >= 0) {
            close(fds[i]);
            fds[i] = -1;
        }
    }
}

ssize_t ahb_wsi_recv_raw(int sock, void *buf, size_t cap, int *out_fds, int out_fd_cap,
                         int *out_nfds) {
    if (!buf || cap == 0) return -EINVAL;
    if (out_nfds) *out_nfds = 0;

    struct iovec iov = {
        .iov_base = buf,
        .iov_len = cap,
    };
    union {
        char buf[CMSG_SPACE(sizeof(int) * AHB_WSI_MAX_FDS)];
        struct cmsghdr align;
    } ctrl;

    struct msghdr hdr;
    memset(&hdr, 0, sizeof(hdr));
    hdr.msg_iov = &iov;
    hdr.msg_iovlen = 1;
    hdr.msg_control = ctrl.buf;
    hdr.msg_controllen = sizeof(ctrl.buf);

    ssize_t n;
    do {
        n = recvmsg(sock, &hdr, MSG_CMSG_CLOEXEC);
    } while (n < 0 && errno == EINTR);

    if (n < 0) return -errno;

    int rx_fds[AHB_WSI_MAX_FDS];
    int rx_count = 0;
    for (int i = 0; i < AHB_WSI_MAX_FDS; i++) rx_fds[i] = -1;

    for (struct cmsghdr *cmsg = CMSG_FIRSTHDR(&hdr); cmsg; cmsg = CMSG_NXTHDR(&hdr, cmsg)) {
        if (cmsg->cmsg_level != SOL_SOCKET || cmsg->cmsg_type != SCM_RIGHTS) continue;
        if (cmsg->cmsg_len < CMSG_LEN(0)) continue;
        size_t data_bytes = cmsg->cmsg_len - CMSG_LEN(0);
        int k = (int)(data_bytes / sizeof(int));
        for (int i = 0; i < k; i++) {
            int fd = -1;
            memcpy(&fd, CMSG_DATA(cmsg) + (size_t)i * sizeof(int), sizeof(int));
            if (fd < 0) continue;
            if (rx_count < AHB_WSI_MAX_FDS) {
                rx_fds[rx_count++] = fd;
            } else {
                close(fd);
            }
        }
    }

    if (hdr.msg_flags & (MSG_TRUNC | MSG_CTRUNC)) {
        close_fd_array(rx_fds, rx_count);
        return -EMSGSIZE;
    }

    if (rx_count > out_fd_cap || (rx_count > 0 && !out_fds)) {
        close_fd_array(rx_fds, rx_count);
        return -EMSGSIZE;
    }

    for (int i = 0; i < rx_count; i++) {
        out_fds[i] = rx_fds[i];
    }
    if (out_nfds) *out_nfds = rx_count;
    return n;
}

int ahb_wsi_send_msg(int sock, const struct lodos_ahb_msg *msg, const int *fds, int nfds) {
    if (!msg) return -EINVAL;
    int err = ahb_wsi_validate_fds(msg, nfds);
    if (err != 0) return err;

    uint8_t wire[AHB_WSI_WIRE_SIZE];
    err = ahb_wsi_msg_encode(msg, wire);
    if (err != 0) return err;

    return ahb_wsi_send_raw(sock, wire, sizeof(wire), fds, nfds);
}

int ahb_wsi_recv_msg(int sock, struct lodos_ahb_msg *out_msg, int *out_fds, int out_fd_cap,
                     int *out_nfds) {
    if (!out_msg) return -EINVAL;
    if (out_nfds) *out_nfds = 0;

    uint8_t wire[AHB_WSI_WIRE_SIZE];
    int tmp_fds[AHB_WSI_MAX_FDS];
    int nfds = 0;
    for (int i = 0; i < AHB_WSI_MAX_FDS; i++) tmp_fds[i] = -1;

    ssize_t n = ahb_wsi_recv_raw(sock, wire, sizeof(wire), tmp_fds, AHB_WSI_MAX_FDS, &nfds);
    if (n < 0) {
        close_fd_array(tmp_fds, nfds);
        return (int)n;
    }
    if (n == 0 && nfds == 0) {
        return 0; /* clean EOF */
    }

    struct lodos_ahb_msg msg;
    int err = ahb_wsi_msg_decode(wire, (size_t)n, &msg);
    if (err != 0) {
        close_fd_array(tmp_fds, nfds);
        return err;
    }
    err = ahb_wsi_validate_fds(&msg, nfds);
    if (err != 0) {
        close_fd_array(tmp_fds, nfds);
        return err;
    }
    if (nfds > out_fd_cap || (nfds > 0 && !out_fds)) {
        close_fd_array(tmp_fds, nfds);
        return -EMSGSIZE;
    }

    *out_msg = msg;
    for (int i = 0; i < nfds; i++) out_fds[i] = tmp_fds[i];
    if (out_nfds) *out_nfds = nfds;
    return 1;
}
