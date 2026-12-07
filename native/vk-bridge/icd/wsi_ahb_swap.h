// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
/* Swapchain slot-set helper for the AHB-WSI zero-copy path (step T253). */
#ifndef LODOS_WSI_AHB_SWAP_H
#define LODOS_WSI_AHB_SWAP_H

#include "ahb_wsi_client.h"
#include "ahb_wsi_select.h"
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

struct wsi_ahb_swap {
    struct ahb_wsi_select_result sel;   /* sel.client valid only if zero_copy */
    int zero_copy;                      /* 1 = slots[] valid, 0 = use shm path */
    uint32_t surface_id, n;
    struct ahb_wsi_slot slots[AHB_WSI_CLIENT_MAX_SLOTS];
    void *map[AHB_WSI_CLIENT_MAX_SLOTS];      /* persistent slot mappings */
    size_t map_size[AHB_WSI_CLIENT_MAX_SLOTS];
};

/* Always returns 0 unless args invalid (-EINVAL: s==NULL, n==0 or
 * n>AHB_WSI_CLIENT_MAX_SLOTS, w/h==0). */
int  wsi_ahb_swap_create(struct wsi_ahb_swap *s, uint32_t surface_id, uint32_t w,
                         uint32_t h, uint32_t n);
/* Direct-render consumers import slots as dma-bufs and do not CPU-map them. */
int  wsi_ahb_swap_create_dmabuf(struct wsi_ahb_swap *s, uint32_t surface_id,
                                uint32_t w, uint32_t h, uint32_t n);
/* Frees slots (ahb_wsi_client_free), unmaps slot mappings, destroys select
 * result; idempotent. */
void wsi_ahb_swap_destroy(struct wsi_ahb_swap *s);

/* Present slot `idx` (host takes ownership). Returns 0 on success, -ENOTSUP if
 * the shm path is active, -EINVAL if idx >= n, else the client rc. */
int  wsi_ahb_swap_present(struct wsi_ahb_swap *s, uint32_t idx,
                          int acquire_fence_fd);

/* Acquire a guest-owned slot, waiting up to timeout_ms for a host release.
 * Writes the slot index to *out_idx and any release fence fd (-1 if none) to
 * *out_release_fence_fd. Returns 0, -ENOTSUP (shm path), -ETIMEDOUT or -errno. */
int  wsi_ahb_swap_acquire(struct wsi_ahb_swap *s, int timeout_ms,
                          uint32_t *out_idx, int *out_release_fence_fd);

/* Wait up to timeout_ms for fence `fd` to become readable. fd < 0 is treated as
 * already signalled. Does NOT close fd. Returns 0, -ETIME on timeout, -errno. */
int wsi_ahb_wait_fence(int fd, int timeout_ms);

/* Copy `rows` rows from `src` (with `src_stride` byte pitch) into the host
 * slot `idx`. Returns 0 on success, -ENOTSUP if shm path active, -EINVAL for
 * invalid args or if the slot was not mapped at create time, -EBUSY if slot
 * is host_owned. */
int  wsi_ahb_swap_write(struct wsi_ahb_swap *s, uint32_t idx,
                        const void *src, uint32_t src_stride, uint32_t rows);

#ifdef __cplusplus
}
#endif

#endif
