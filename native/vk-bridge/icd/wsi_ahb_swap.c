// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
/* Swapchain slot-set helper for the AHB-WSI zero-copy path (step T253).
 * Picks the WSI path and allocates N host slots; any failure falls back to
 * the shm path cleanly. */
#include "wsi_ahb_swap.h"

#include <errno.h>
#include <stdio.h>
#include <string.h>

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
