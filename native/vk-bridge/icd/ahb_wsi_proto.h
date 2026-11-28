// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
/* C11 mirror of native/lodos-wl/src/ahb_proto.rs wire protocol and SCM_RIGHTS fd passing
 * (docs/design/wsi-ahb-export.md Protocol). Byte-for-byte identical 56-byte LE layout. */
#ifndef LODOS_AHB_WSI_PROTO_H
#define LODOS_AHB_WSI_PROTO_H

#include <stddef.h>
#include <stdint.h>
#include <sys/types.h>

#ifdef __cplusplus
extern "C" {
#endif

#define AHB_WSI_MAGIC 0x4248414Cu /* 'LAHB' little-endian */
#define AHB_WSI_VERSION 1u
#define AHB_WSI_WIRE_SIZE 56u
#define AHB_WSI_MAX_FDS 4
#define AHB_WSI_DEFAULT_MAX_SLOTS 3u

#define AHB_WSI_DRM_FORMAT_ABGR8888 0x34324241u
#define AHB_WSI_DRM_FORMAT_XBGR8888 0x34324258u
#define AHB_WSI_DRM_FORMAT_MOD_LINEAR 0ull

#define AHB_WSI_FLAG_HAS_FD (1u << 0)
#define AHB_WSI_FLAG_Y_INVERTED (1u << 1)

enum lodos_ahb_op {
    AHB_OP_HELLO = 1,
    AHB_OP_ALLOC_SLOT = 2,
    AHB_OP_ALLOC_REPLY = 3,
    AHB_OP_PRESENT = 4,
    AHB_OP_RELEASE = 5,
    AHB_OP_FREE_SLOT = 6,
};

struct lodos_ahb_msg {
    uint32_t magic;        /* AHB_WSI_MAGIC (offset 0) */
    uint16_t version;      /* AHB_WSI_VERSION (offset 4) */
    uint16_t opcode;       /* enum lodos_ahb_op (offset 6) */
    uint32_t req_id;       /* echoed in reply (offset 8) */
    uint32_t surface_id;   /* Wayland wl_surface id or token (offset 12) */
    uint32_t slot_id;      /* 0..7 host-assigned buffer slot (offset 16) */
    uint32_t width;        /* pixels (offset 20) */
    uint32_t height;       /* pixels (offset 24) */
    uint32_t stride_bytes; /* row pitch in bytes (offset 28) */
    uint32_t drm_fourcc;   /* DRM_FORMAT_ABGR8888 or XBGR8888 (offset 32) */
    uint32_t reserved;     /* 0; explicit pad before 64-bit drm_modifier (offset 36) */
    uint64_t drm_modifier; /* DRM_FORMAT_MOD_LINEAR (0) initially (offset 40) */
    int32_t  status;       /* 0 = OK, negative errno on error (offset 48) */
    uint32_t flags;        /* bit 0: has_fd, bit 1: y_inverted (offset 52) */
};

_Static_assert(sizeof(struct lodos_ahb_msg) == AHB_WSI_WIRE_SIZE,
               "lodos_ahb_msg must stay 56 bytes to match Rust ahb_proto::WIRE_SIZE");

/* Initialize a lodos_ahb_msg with valid magic/version and zeroed fields. */
static inline struct lodos_ahb_msg ahb_wsi_msg_init(uint16_t opcode, uint32_t req_id) {
    struct lodos_ahb_msg m = {
        .magic = AHB_WSI_MAGIC,
        .version = AHB_WSI_VERSION,
        .opcode = opcode,
        .req_id = req_id,
    };
    return m;
}

/* Validate opcode value (1..6). Returns 0 if valid, -EPROTO otherwise. */
int ahb_wsi_opcode_valid(uint16_t opcode);

/* Validate fd count + AHB_WSI_FLAG_HAS_FD rules for msg. Returns 0 or -EINVAL. */
int ahb_wsi_validate_fds(const struct lodos_ahb_msg *msg, int nfds);

/* Serialize msg into fixed 56-byte little-endian wire buffer. Returns 0 or -EINVAL/-EPROTO. */
int ahb_wsi_msg_encode(const struct lodos_ahb_msg *msg, uint8_t out[AHB_WSI_WIRE_SIZE]);

/* Deserialize fixed 56-byte LE wire buffer into out, checking length/magic/version/opcode. */
int ahb_wsi_msg_decode(const uint8_t *buf, size_t len, struct lodos_ahb_msg *out);

/* Create AF_UNIX SOCK_SEQPACKET | SOCK_CLOEXEC socketpair. Returns 0 or -errno. */
int ahb_wsi_seqpacket_pair(int sv[2]);

/* Send msg + optional ancillary fds over SOCK_SEQPACKET via SCM_RIGHTS. Returns 0 or -errno. */
int ahb_wsi_send_msg(int sock, const struct lodos_ahb_msg *msg, const int *fds, int nfds);

/* Receive msg + SCM_RIGHTS fds over SOCK_SEQPACKET.
 * Returns 1 on valid message, 0 on clean EOF, negative errno on error (closes any received fds). */
int ahb_wsi_recv_msg(int sock, struct lodos_ahb_msg *out_msg, int *out_fds, int out_fd_cap,
                     int *out_nfds);

/* Low-level raw SEQPACKET send/recv helpers (exposed for testing malformed/fd-count error paths). */
int ahb_wsi_send_raw(int sock, const void *buf, size_t len, const int *fds, int nfds);
ssize_t ahb_wsi_recv_raw(int sock, void *buf, size_t cap, int *out_fds, int out_fd_cap,
                         int *out_nfds);

#ifdef __cplusplus
}
#endif

#endif
