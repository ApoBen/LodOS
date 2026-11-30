// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
/* Guest-side E2E test binary talking to Rust ahb-mock-server over AF_UNIX SOCK_SEQPACKET. */
#define _POSIX_C_SOURCE 200809L

#include "ahb_wsi_client.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

#define NUM_SLOTS  3u
#define NUM_FRAMES 9u
#define SURF_ID    1u
#define WIDTH      64u
#define HEIGHT     64u

int main(int argc, char **argv) {
    if (argc < 2) {
        fprintf(stderr, "usage: %s <socket_path>\n", argc > 0 ? argv[0] : "ahb_e2e_client");
        return 2;
    }

    struct ahb_wsi_client cli;
    if (ahb_wsi_client_connect(&cli, argv[1]) < 0) {
        fprintf(stderr, "ahb_wsi_client_connect failed\n");
        return 1;
    }

    uint32_t max_slots = 0;
    if (ahb_wsi_client_hello(&cli, NUM_SLOTS, &max_slots) < 0 || max_slots < NUM_SLOTS) {
        fprintf(stderr, "ahb_wsi_client_hello failed (max_slots=%u)\n", max_slots);
        ahb_wsi_client_destroy(&cli);
        return 1;
    }

    struct ahb_wsi_slot slots[NUM_SLOTS];
    memset(slots, 0, sizeof(slots));
    for (uint32_t i = 0; i < NUM_SLOTS; i++) {
        slots[i].fd = -1;
    }

    if (ahb_wsi_client_alloc_slots(&cli, SURF_ID, NUM_SLOTS, WIDTH, HEIGHT,
                                   AHB_WSI_DRM_FORMAT_ABGR8888, 0u, slots) < 0) {
        fprintf(stderr, "ahb_wsi_client_alloc_slots failed\n");
        ahb_wsi_client_destroy(&cli);
        return 1;
    }

    uint8_t *maps[NUM_SLOTS] = { NULL, NULL, NULL };
    size_t map_sizes[NUM_SLOTS] = { 0, 0, 0 };
    for (uint32_t i = 0; i < NUM_SLOTS; i++) {
        size_t sz = (size_t)slots[i].stride_bytes * (size_t)slots[i].height;
        if (sz < 16u || slots[i].fd < 0) {
            fprintf(stderr, "invalid slot %u metadata\n", i);
            goto fail;
        }
        void *p = mmap(NULL, sz, PROT_READ | PROT_WRITE, MAP_SHARED, slots[i].fd, 0);
        if (p == MAP_FAILED) {
            perror("mmap");
            goto fail;
        }
        maps[i] = (uint8_t *)p;
        map_sizes[i] = sz;
    }

    /* T258: if LODOS_E2E_PIXEL is set, fill slot 0 with the pixel pattern and
 * compute a guest-side FNV-1a 64 checksum before the first present. */
    if (getenv("LODOS_E2E_PIXEL")) {
        for (uint32_t r = 0; r < HEIGHT; r++) {
            for (uint32_t i = 0; i < WIDTH * 4; i++) {
                maps[0][r * slots[0].stride_bytes + i] = (uint8_t)(r * 7 + i);
            }
        }
        uint64_t fnv = 0xcbf29ce484222325ULL;
        for (uint32_t r = 0; r < HEIGHT; r++) {
            for (uint32_t i = 0; i < WIDTH * 4; i++) {
                fnv ^= (uint64_t)maps[0][r * slots[0].stride_bytes + i];
                fnv = fnv * 0x100000001b3ULL;
            }
        }
        uint32_t slot_id = slots[0].slot_id;
        printf("GUEST_SUM slot=%u sum=%016lx\n", slot_id, fnv);
    }

    for (uint32_t f = 0; f < NUM_FRAMES; f++) {
        uint32_t s = f % NUM_SLOTS;
        uint8_t pat = (uint8_t)(0xA0u + f);
        if (f != 0 || !getenv("LODOS_E2E_PIXEL")) {
            memset(maps[s], pat, 16u);
        }
        /* else: in pixel mode skip the f==0 memset to preserve the pattern */

        if (ahb_wsi_client_present(&cli, SURF_ID, &slots[s], -1, 0u) < 0) {
            fprintf(stderr, "present failed on frame %u\n", f);
            goto fail;
        }

        uint32_t rel_slot = UINT32_MAX;
        int rel_fence = -1;
        if (ahb_wsi_client_wait_release(&cli, &rel_slot, 5000, &rel_fence, slots, NUM_SLOTS) < 0) {
            fprintf(stderr, "wait_release failed on frame %u\n", f);
            goto fail;
        }
        if (rel_fence >= 0) {
            close(rel_fence);
        }
        if (rel_slot != slots[s].slot_id) {
            fprintf(stderr, "unexpected release slot %u != %u\n", rel_slot, slots[s].slot_id);
            goto fail;
        }
    }

    for (uint32_t i = 0; i < NUM_SLOTS; i++) {
        if (maps[i] != NULL) {
            munmap(maps[i], map_sizes[i]);
            maps[i] = NULL;
        }
        if (ahb_wsi_client_free(&cli, SURF_ID, &slots[i]) < 0) {
            fprintf(stderr, "free failed on slot %u\n", i);
            goto fail;
        }
    }

    ahb_wsi_client_destroy(&cli);
    printf("E2E_CLIENT OK frames=%u\n", NUM_FRAMES);
    return 0;

fail:
    for (uint32_t i = 0; i < NUM_SLOTS; i++) {
        if (maps[i] != NULL) {
            munmap(maps[i], map_sizes[i]);
        }
        if (slots[i].fd >= 0) {
            close(slots[i].fd);
        }
    }
    ahb_wsi_client_destroy(&cli);
    return 1;
}
