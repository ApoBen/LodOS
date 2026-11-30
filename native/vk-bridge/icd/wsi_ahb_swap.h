// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
/* Swapchain slot-set helper for the AHB-WSI zero-copy path (step T253). */
#ifndef LODOS_WSI_AHB_SWAP_H
#define LODOS_WSI_AHB_SWAP_H

#include "ahb_wsi_client.h"
#include "ahb_wsi_select.h"
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

struct wsi_ahb_swap {
    struct ahb_wsi_select_result sel;   /* sel.client valid only if zero_copy */
    int zero_copy;                      /* 1 = slots[] valid, 0 = use shm path */
    uint32_t surface_id, n;
    struct ahb_wsi_slot slots[AHB_WSI_CLIENT_MAX_SLOTS];
};

/* Always returns 0 unless args invalid (-EINVAL: s==NULL, n==0 or
 * n>AHB_WSI_CLIENT_MAX_SLOTS, w/h==0). */
int  wsi_ahb_swap_create(struct wsi_ahb_swap *s, uint32_t surface_id, uint32_t w,
                         uint32_t h, uint32_t n);
/* Frees slots (ahb_wsi_client_free), destroys select result; idempotent. */
void wsi_ahb_swap_destroy(struct wsi_ahb_swap *s);

#ifdef __cplusplus
}
#endif

#endif
