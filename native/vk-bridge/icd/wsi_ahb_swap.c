// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
/* Swapchain slot-set helper for the AHB-WSI zero-copy path (step T253).
 * Picks the WSI path and allocates N host slots; any failure falls back to
 * the shm path cleanly. */
#include "wsi_ahb_swap.h"

#include <errno.h>
#include <poll.h>
#include <stdio.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

int wsi_ahb_wait_fence(int fd, int timeout_ms) {
    if (fd < 0) return 0;
    struct pollfd p = { .fd = fd, .events = POLLIN };
    int rc;
    do {
        rc = poll(&p, 1, timeout_ms);
    } while (rc < 0 && errno == EINTR);
    if (rc < 0) return -errno;
    if (rc == 0) return -ETIME;
    return 0;
}

static int swap_create(struct wsi_ahb_swap *s, uint32_t surface_id, uint32_t w,
                       uint32_t h, uint32_t n, int map_slots) {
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

    if (!map_slots) {
        fprintf(stderr, "LODOS_WSI_PATH=zero_copy_dmabuf slots=%u %ux%u\n", n, w, h);
        return 0;
    }

    /* Map every slot once up front; per-present mapping costs a syscall pair. */
    for (uint32_t i = 0; i < n; i++) {
        s->map_size[i] = (size_t)s->slots[i].stride_bytes * s->slots[i].height;
        s->map[i] = mmap(NULL, s->map_size[i], PROT_READ | PROT_WRITE,
                         MAP_SHARED, s->slots[i].fd, 0);
        if (s->map[i] == MAP_FAILED) {
            int merr = errno;
            s->map[i] = NULL;
            for (uint32_t j = 0; j < i; j++) {
                if (s->map[j]) {
                    munmap(s->map[j], s->map_size[j]);
                    s->map[j] = NULL;
                    s->map_size[j] = 0;
                }
            }
            for (uint32_t j = 0; j < n; j++) {
                if (s->slots[j].fd >= 0) {
                    (void)ahb_wsi_client_free(s->sel.client, s->surface_id,
                                              &s->slots[j]);
                }
            }
            ahb_wsi_select_result_destroy(&s->sel);
            s->zero_copy = 0;
            fprintf(stderr, "LODOS_WSI_PATH=shm reason=mmap_failed:%s\n",
                    strerror(merr));
            return 0;
        }
    }

    fprintf(stderr, "LODOS_WSI_PATH=zero_copy slots=%u %ux%u\n", n, w, h);
    return 0;
}

int wsi_ahb_swap_create(struct wsi_ahb_swap *s, uint32_t surface_id, uint32_t w,
                        uint32_t h, uint32_t n) {
    return swap_create(s, surface_id, w, h, n, 1);
}

int wsi_ahb_swap_create_dmabuf(struct wsi_ahb_swap *s, uint32_t surface_id,
                               uint32_t w, uint32_t h, uint32_t n) {
    return swap_create(s, surface_id, w, h, n, 0);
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

int wsi_ahb_swap_write(struct wsi_ahb_swap *s, uint32_t idx,
                       const void *src, uint32_t src_stride, uint32_t rows) {
    if (!s || !s->zero_copy) return -ENOTSUP;
    if (idx >= s->n) return -EINVAL;
    if (!src) return -EINVAL;
    if (src_stride == 0) return -EINVAL;

    const struct ahb_wsi_slot *slot = &s->slots[idx];
    if (slot->host_owned) return -EBUSY;
    if (rows > slot->height) return -EINVAL;
    uint8_t *map = (uint8_t *)s->map[idx];
    if (!map) return -EINVAL;

    /* Swapchain pixels are B8G8R8A8 (wsi_wayland.c accepts only that format) but the slot is
     * DRM ABGR8888 (R first in memory), so swap B<->R per pixel or the host shows red as blue. */
    const uint8_t *src_row = (const uint8_t *)src;
    uint8_t *dst_row = map;
    for (uint32_t r = 0; r < rows; r++) {
        const uint8_t *src_data = src_row + r * src_stride;
        uint8_t *dst_data = dst_row + r * slot->stride_bytes;
        size_t copy_bytes = src_stride < slot->stride_bytes ? src_stride : slot->stride_bytes;
        size_t px_bytes = copy_bytes & ~(size_t)3;
        for (size_t i = 0; i < px_bytes; i += 4) {
            dst_data[i + 0] = src_data[i + 2];
            dst_data[i + 1] = src_data[i + 1];
            dst_data[i + 2] = src_data[i + 0];
            dst_data[i + 3] = src_data[i + 3];
        }
        memcpy(dst_data + px_bytes, src_data + px_bytes, copy_bytes - px_bytes);
    }

    return 0;
}

/* Consume RELEASEs already queued (non-blocking: wait_release with timeout 0) so the
 * socket close after the FREE msgs does not reset the connection and drop them.
 * shortcut: drains only what is queued now; a RELEASE that arrives later can still
 * be lost, upgrade with shutdown(SHUT_WR) and reading the host to EOF. */
static void drain_pending_releases(struct wsi_ahb_swap *s) {
    for (;;) {
        uint32_t slot_id = 0;
        int fence_fd = -1;
        int rc = ahb_wsi_client_wait_release(s->sel.client, &slot_id, 0, &fence_fd,
                                             s->slots, s->n);
        if (fence_fd >= 0) close(fence_fd);
        if (rc != 0) return; /* -ETIMEDOUT: queue empty; other errors: stop */
    }
}

void wsi_ahb_swap_destroy(struct wsi_ahb_swap *s) {
    if (!s) return;

    for (uint32_t i = 0; i < s->n; i++) {
        if (s->map[i]) {
            munmap(s->map[i], s->map_size[i]);
            s->map[i] = NULL;
            s->map_size[i] = 0;
        }
    }

    if (s->zero_copy && s->sel.client) {
        drain_pending_releases(s);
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
