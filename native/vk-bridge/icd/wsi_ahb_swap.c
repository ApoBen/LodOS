// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
/* Swapchain slot-set helper for the AHB-WSI zero-copy path (step T253).
 * Picks the WSI path and allocates N host slots; any failure falls back to
 * the shm path cleanly. */
#include "wsi_ahb_swap.h"

#include <errno.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

int wsi_ahb_swap_create(struct wsi_ahb_swap *s, uint32_t surface_id, uint32_t w,
                        uint32_t h, uint32_t n) {
    if (!s || n == 0 || n > AHB_WSI_CLIENT_MAX_SLOTS || w == 0 || h == 0) {
        return -EINVAL;
    }

    memset(s, 0, sizeof(*s));
    s->surface_id = surface_id;
    s->n = n;

    int rc = ahb_wsi_select(&s->sel);
    if (rc < 0 || s->sel.path != AHB_PATH_ZERO_COPY || !s->sel.client) {
        /* Selection already reported the shm reason (or hello failure). */
        ahb_wsi_select_result_destroy(&s->sel);
        s->zero_copy = 0;
        return 0;
    }

    rc = ahb_wsi_client_alloc_slots(s->sel.client, surface_id, n, w, h,
                                    AHB_WSI_DRM_FORMAT_ABGR8888, 0 /* linear */,
                                    s->slots);
    if (rc < 0) {
        ahb_wsi_select_result_destroy(&s->sel);
        s->zero_copy = 0;
        fprintf(stderr, "LODOS_WSI_PATH=shm reason=alloc_failed:%s\n",
                strerror(-rc));
        return 0;
    }

    s->zero_copy = 1;
    fprintf(stderr, "LODOS_WSI_PATH=zero_copy slots=%u %ux%u\n", n, w, h);
    return 0;
}

int wsi_ahb_swap_present(struct wsi_ahb_swap *s, uint32_t idx,
                         int acquire_fence_fd) {
    if (!s || !s->zero_copy) return -ENOTSUP;
    if (idx >= s->n) return -EINVAL;
    return ahb_wsi_client_present(s->sel.client, s->surface_id, &s->slots[idx],
                                  acquire_fence_fd, 0);
}

int wsi_ahb_swap_acquire(struct wsi_ahb_swap *s, int timeout_ms,
                         uint32_t *out_idx, int *out_release_fence_fd) {
    if (out_release_fence_fd) *out_release_fence_fd = -1;
    if (!s || !s->zero_copy) return -ENOTSUP;
    if (!out_idx) return -EINVAL;

    /* Fast path: any slot the host does not own is immediately available. */
    for (uint32_t i = 0; i < s->n; i++) {
        if (!s->slots[i].host_owned) {
            *out_idx = i;
            return 0;
        }
    }

    /* All slots are host-owned; wait for a release message. */
    uint32_t slot_id = 0;
    int fence_fd = -1;
    int rc = ahb_wsi_client_wait_release(s->sel.client, &slot_id, timeout_ms,
                                         &fence_fd, s->slots, s->n);
    if (rc < 0) {
        if (fence_fd >= 0) close(fence_fd);
        return rc;
    }

    for (uint32_t i = 0; i < s->n; i++) {
        if (s->slots[i].slot_id == slot_id) {
            *out_idx = i;
            if (out_release_fence_fd) {
                *out_release_fence_fd = fence_fd;
            } else if (fence_fd >= 0) {
                close(fence_fd);
            }
            return 0;
        }
    }

    if (fence_fd >= 0) close(fence_fd);
    return -ENOENT;
}

void wsi_ahb_swap_destroy(struct wsi_ahb_swap *s) {
    if (!s) return;

    if (s->zero_copy && s->sel.client) {
        for (uint32_t i = 0; i < s->n; i++) {
            if (s->slots[i].fd >= 0) {
                (void)ahb_wsi_client_free(s->sel.client, s->surface_id,
                                          &s->slots[i]);
            }
        }
    }
    ahb_wsi_select_result_destroy(&s->sel);
    memset(s, 0, sizeof(*s));
}
