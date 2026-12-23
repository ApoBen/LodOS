#include <time.h>
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
/* wlroots allocator backed by AHB-WSI host slots (step T260-1).
 * Reuses struct wsi_ahb_swap for connect/HELLO/alloc/present/acquire/free;
 * this file only wraps its slots as wlr_allocator/wlr_buffer. */
#ifndef WLR_USE_UNSTABLE
#define WLR_USE_UNSTABLE
#endif
#include "lodos_ahb.h"

#include "wsi_ahb_swap.h"

#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <wlr/interfaces/wlr_buffer.h>

#define LODOS_AHB_SLOTS 3u

struct lodos_ahb_buffer;

struct lodos_ahb_allocator {
    struct wlr_allocator base;
    struct wsi_ahb_swap swap;
    int width, height;
    struct lodos_ahb_buffer *bufs[LODOS_AHB_SLOTS];
    uint32_t live;   /* buffers alive; wlroots buffers may outlive the allocator */
    bool destroyed;
};

struct lodos_ahb_buffer {
    struct wlr_buffer base;
    struct lodos_ahb_allocator *a;
    uint32_t idx;
    int acquire_fence_fd;
};


static void buffer_destroy(struct wlr_buffer *buffer) {
    struct lodos_ahb_buffer *b = (struct lodos_ahb_buffer *)buffer;
    struct lodos_ahb_allocator *a = b->a;
    if (b->acquire_fence_fd >= 0) close(b->acquire_fence_fd);
    if (a->bufs[b->idx] == b) {
        a->bufs[b->idx] = NULL;
    }
    /* Slot fds stay owned by the swap. */
    free(b);
    if (--a->live == 0 && a->destroyed) {
        free(a);
    }
}

static bool buffer_get_dmabuf(struct wlr_buffer *buffer,
                              struct wlr_dmabuf_attributes *attribs) {
    struct lodos_ahb_buffer *b = (struct lodos_ahb_buffer *)buffer;
    const struct ahb_wsi_slot *slot = &b->a->swap.slots[b->idx];
    if (b->a->destroyed || slot->fd < 0) {
        return false;
    }
    memset(attribs, 0, sizeof(*attribs));
    attribs->width = (int32_t)slot->width;
    attribs->height = (int32_t)slot->height;
    attribs->format = slot->drm_fourcc;
    attribs->modifier = slot->drm_modifier;
    attribs->n_planes = 1;
    attribs->fd[0] = slot->fd;
    attribs->stride[0] = slot->stride_bytes;
    attribs->offset[0] = 0;
    return true;
}

static const struct wlr_buffer_impl buffer_impl = {
    .destroy = buffer_destroy,
    .get_dmabuf = buffer_get_dmabuf,
};

static struct wlr_buffer *allocator_create_buffer(struct wlr_allocator *alloc,
                                                  int width, int height,
                                                  const struct wlr_drm_format *format) {
    struct lodos_ahb_allocator *a = (struct lodos_ahb_allocator *)alloc;
    (void)format;
    uint32_t idx = 0;
    while (idx < a->swap.n && a->bufs[idx] != NULL) {
        idx++;
    }
    if (width != a->width || height != a->height || idx >= a->swap.n) {
        return NULL;
    }

    struct lodos_ahb_buffer *b = calloc(1, sizeof(*b));
    if (!b) {
        return NULL;
    }
    b->a = a;
    b->idx = idx;
    b->acquire_fence_fd = -1;
    wlr_buffer_init(&b->base, &buffer_impl, width, height);
    a->bufs[idx] = b;
    a->live++;
    return &b->base;
}

static void allocator_destroy(struct wlr_allocator *alloc) {
    struct lodos_ahb_allocator *a = (struct lodos_ahb_allocator *)alloc;
    a->destroyed = true;
    /* Close the host connection now, not with the last buffer: the host serves one
     * connection at a time, and on a resize the old swapchain still holds buffers
     * while the new allocator says hello. */
    wsi_ahb_swap_destroy(&a->swap);
    if (a->live == 0) {
        free(a);
    }
}

static const struct wlr_allocator_interface allocator_impl = {
    .create_buffer = allocator_create_buffer,
    .destroy = allocator_destroy,
};

struct wlr_allocator *wlr_lodos_ahb_allocator_create(uint32_t surface_id,
                                                     int width, int height) {
    if (width <= 0 || height <= 0) {
        return NULL;
    }

    struct lodos_ahb_allocator *a = calloc(1, sizeof(*a));
    if (!a) {
        return NULL;
    }
    a->width = width;
    a->height = height;

    if (wsi_ahb_swap_create_dmabuf(&a->swap, surface_id, (uint32_t)width,
                                   (uint32_t)height, LODOS_AHB_SLOTS) != 0 ||
        !a->swap.zero_copy) {
        wsi_ahb_swap_destroy(&a->swap);
        free(a);
        fprintf(stderr, "LODOS_WLR_AHB fallback: unable to allocate/import AHB dma-buf slots\n");
        return NULL;
    }

    wlr_allocator_init(&a->base, &allocator_impl, WLR_BUFFER_CAP_DMABUF);
    return &a->base;
}

int lodos_ahb_buffer_slot(struct wlr_buffer *buffer) {
    if (!buffer || buffer->impl != &buffer_impl) {
        return -1;
    }
    return (int)((struct lodos_ahb_buffer *)buffer)->idx;
}

void lodos_ahb_buffer_set_acquire_fence(struct wlr_buffer *buffer, int fd) {
    if (lodos_ahb_buffer_slot(buffer) < 0) { if (fd >= 0) close(fd); return; }
    struct lodos_ahb_buffer *b = (struct lodos_ahb_buffer *)buffer;
    if (b->acquire_fence_fd >= 0) close(b->acquire_fence_fd);
    b->acquire_fence_fd = fd;
}

int lodos_ahb_buffer_take_acquire_fence(struct wlr_buffer *buffer) {
    if (lodos_ahb_buffer_slot(buffer) < 0) return -1;
    struct lodos_ahb_buffer *b = (struct lodos_ahb_buffer *)buffer;
    int fd = b->acquire_fence_fd;
    b->acquire_fence_fd = -1;
    return fd;
}

bool lodos_ahb_buffer_present(struct wlr_buffer *buffer, int acquire_fence_fd) {
    if (lodos_ahb_buffer_slot(buffer) < 0) {
        return false;
    }
    struct lodos_ahb_buffer *b = (struct lodos_ahb_buffer *)buffer;
    if (b->a->destroyed) {
        return false; /* leftover buffer of the size before a resize */
    }
    struct wsi_ahb_swap *s = &b->a->swap;
    struct timespec T387a; clock_gettime(CLOCK_MONOTONIC, &T387a); int T387ho = s->slots[b->idx].host_owned;
    /* Consume queued RELEASEs (else the socket fills up); wait boundedly (100 ms)
     * only if this very slot is still host-owned. */
    for (;;) {
        uint32_t slot_id = 0;
        int fence_fd = -1;
        int rc = ahb_wsi_client_wait_release(s->sel.client, &slot_id,
                                             s->slots[b->idx].host_owned ? 100 : 0,
                                             &fence_fd, s->slots, s->n);
        if (fence_fd >= 0) {
            wsi_ahb_wait_fence(fence_fd, 100);
            close(fence_fd);
        }
        if (rc != 0) {
            break;
        }
    }
    struct timespec T387b; clock_gettime(CLOCK_MONOTONIC, &T387b);
    int T387r = wsi_ahb_swap_present(s, b->idx, acquire_fence_fd);
    struct timespec T387c; clock_gettime(CLOCK_MONOTONIC, &T387c);
    static int plog = -1; if (plog < 0) plog = getenv("LODOS_PRESENT_LOG") != NULL; // per-frame: tests only
    if (plog) fprintf(stderr, "T387TS present idx=%u ho=%d fence=%d wait_ms=%.2f present_ms=%.2f t=%.3f\n", b->idx, T387ho, acquire_fence_fd,
        (T387b.tv_sec-T387a.tv_sec)*1e3+(T387b.tv_nsec-T387a.tv_nsec)/1e6,
        (T387c.tv_sec-T387b.tv_sec)*1e3+(T387c.tv_nsec-T387b.tv_nsec)/1e6, T387c.tv_sec+T387c.tv_nsec/1e9);
    return T387r == 0;
}

int lodos_ahb_allocator_wait_release(struct wlr_allocator *alloc,
                                     int timeout_ms, uint32_t *out_idx) {
    struct lodos_ahb_allocator *a = (struct lodos_ahb_allocator *)alloc;
    if (!a || !out_idx) {
        return -EINVAL;
    }

    uint32_t idx = 0;
    int release_fence_fd = -1;
    int rc = wsi_ahb_swap_acquire(&a->swap, timeout_ms, &idx,
                                  &release_fence_fd);
    if (rc < 0) {
        return rc;
    }

    rc = wsi_ahb_wait_fence(release_fence_fd, timeout_ms);
    if (release_fence_fd >= 0) {
        close(release_fence_fd);
    }
    if (rc == 0) {
        *out_idx = idx;
    }
    return rc;
}
