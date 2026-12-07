// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
/* wlroots allocator backed by AHB-WSI host slots (step T260-1). */
#ifndef LODOS_WLR_AHB_H
#define LODOS_WLR_AHB_H

#ifndef WLR_USE_UNSTABLE
#define WLR_USE_UNSTABLE
#endif
#include <stdbool.h>
#include <stdint.h>
#include <wlr/render/allocator.h>
#include <wlr/types/wlr_buffer.h>

/* Create a 3-slot allocator for a surface of exactly width x height.
 * Returns NULL (and logs "LODOS_WLR_AHB fallback") if the host cannot provide
 * zero-copy slots. */
struct wlr_allocator *wlr_lodos_ahb_allocator_create(uint32_t surface_id,
                                                     int width, int height);

/* Slot index of a buffer from this allocator, -1 for any other wlr_buffer. */
int lodos_ahb_buffer_slot(struct wlr_buffer *buffer);

/* Present `buffer` to the host; acquire_fence_fd is borrowed (-1 if none). */
bool lodos_ahb_buffer_present(struct wlr_buffer *buffer, int acquire_fence_fd);
/* Takes ownership of fd; -1 clears any pending acquire fence. */
void lodos_ahb_buffer_set_acquire_fence(struct wlr_buffer *buffer, int fd);
/* Transfers the pending fence to the caller, or returns -1. */
int lodos_ahb_buffer_take_acquire_fence(struct wlr_buffer *buffer);

/* Wait for a host release, write its slot index to *out_idx. Returns 0,
 * -ETIME on timeout, or a negative errno. */
int lodos_ahb_allocator_wait_release(struct wlr_allocator *alloc,
                                     int timeout_ms, uint32_t *out_idx);

#endif
