// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
/* C11 guest client state machine for AHB-WSI zero-copy display (step T220-5 prep). */
#ifndef LODOS_AHB_WSI_CLIENT_H
#define LODOS_AHB_WSI_CLIENT_H

#include "ahb_wsi_proto.h"
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define AHB_WSI_CLIENT_MAX_SLOTS 8u

struct ahb_wsi_slot {
    int      fd;           /* guest-owned dmabuf/memfd (-1 if closed/unallocated) */
    uint32_t slot_id;
    uint32_t width;
    uint32_t height;
    uint32_t stride_bytes;
    uint32_t drm_fourcc;
    uint64_t drm_modifier;
    int      host_owned;
};

struct ahb_wsi_client {
    int      sock_fd;
    uint32_t next_req_id;
    uint32_t max_slots;
    int      hello_ok;
};

/* Initialize client from an already-connected AF_UNIX SOCK_SEQPACKET fd (takes ownership). */
int ahb_wsi_client_from_fd(struct ahb_wsi_client *c, int sock_fd);

/* Connect to a filesystem AF_UNIX SOCK_SEQPACKET socket path (or '@name' abstract). */
int ahb_wsi_client_connect(struct ahb_wsi_client *c, const char *path);

/* Send OP_HELLO and receive negotiated max_slots (written to *out_max_slots if non-NULL). */
int ahb_wsi_client_hello(struct ahb_wsi_client *c, uint32_t desired_max_slots,
                         uint32_t *out_max_slots);

/* Request `n` host AHB/dmabuf slots for `surface_id`.
 * Caller must supply `out_slots` array with capacity >= n. On error, frees any partially allocated slots. */
int ahb_wsi_client_alloc_slots(struct ahb_wsi_client *c, uint32_t surface_id, uint32_t n,
                               uint32_t width, uint32_t height, uint32_t drm_fourcc,
                               uint64_t drm_modifier, struct ahb_wsi_slot *out_slots);

/* Present a guest-owned slot with optional `acquire_fence_fd` (>= 0 to attach, -1 if none).
 * Caller retains ownership of `acquire_fence_fd` and closes it when appropriate. */
int ahb_wsi_client_present(struct ahb_wsi_client *c, uint32_t surface_id,
                           struct ahb_wsi_slot *slot, int acquire_fence_fd, uint32_t extra_flags);

/* Poll up to `timeout_ms` (<0 infinite) for OP_RELEASE.
 * Sets *out_release_fence_fd to received fd or -1. Returns 0 on success, -ETIMEDOUT, or -errno. */
int ahb_wsi_client_wait_release(struct ahb_wsi_client *c, uint32_t *out_slot_id, int timeout_ms,
                                int *out_release_fence_fd, struct ahb_wsi_slot *slots,
                                uint32_t nslots);

/* Free a single slot (sends OP_FREE_SLOT best-effort and closes slot->fd). */
int ahb_wsi_client_free(struct ahb_wsi_client *c, uint32_t surface_id,
                        struct ahb_wsi_slot *slot);

/* Close client socket and reset struct state (does not touch already-freed slots). */
void ahb_wsi_client_destroy(struct ahb_wsi_client *c);

#ifdef __cplusplus
}
#endif

#endif
