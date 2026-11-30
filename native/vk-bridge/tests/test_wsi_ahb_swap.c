// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
/* C11 unit tests for wsi_ahb_swap vs an in-process mock server thread (step T253). */
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include "../icd/wsi_ahb_swap.h"

#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/un.h>
#include <time.h>
#include <unistd.h>

static int g_passed = 0;

#define TEST_ASSERT(cond) do { \
    if (!(cond)) { \
        fprintf(stderr, "FAIL %s:%d: %s\n", __func__, __LINE__, #cond); \
        exit(1); \
    } \
} while (0)

enum mock_mode {
    MOCK_NORMAL = 0,
    MOCK_CLOSE_ON_ALLOC = 1,
};

struct mock_args {
    int lfd;      /* listening fd, mock accepts on it */
    int sock_fd;  /* accepted conn (-1 once closed) */
    enum mock_mode mode;
};

static int make_memfd(size_t sz) {
    int fd = (int)syscall(SYS_memfd_create, "swap_mock", MFD_CLOEXEC);
    TEST_ASSERT(fd >= 0);
    TEST_ASSERT(ftruncate(fd, (off_t)sz) == 0);
    return fd;
}

static void *mock_server_thread(void *arg) {
    struct mock_args *ma = arg;
    int slot_memfds[AHB_WSI_CLIENT_MAX_SLOTS];
    uint32_t next_slot = 0;

    for (uint32_t i = 0; i < AHB_WSI_CLIENT_MAX_SLOTS; i++) slot_memfds[i] = -1;

    /* Serve the accepted connection, not the listening fd. */
    ma->sock_fd = accept(ma->lfd, NULL, NULL);
    if (ma->sock_fd < 0) return NULL;

    for (;;) {
        struct lodos_ahb_msg req;
        int fds[AHB_WSI_MAX_FDS];
        int nfds = 0;
        int rc = ahb_wsi_recv_msg(ma->sock_fd, &req, fds, AHB_WSI_MAX_FDS, &nfds);
        if (rc <= 0) break;

        if (req.opcode == AHB_OP_HELLO) {
            struct lodos_ahb_msg rep = ahb_wsi_msg_init(AHB_OP_HELLO, req.req_id);
            rep.slot_id = 3u;
            rep.drm_fourcc = AHB_WSI_DRM_FORMAT_ABGR8888;
            TEST_ASSERT(ahb_wsi_send_msg(ma->sock_fd, &rep, NULL, 0) == 0);
        } else if (req.opcode == AHB_OP_ALLOC_SLOT) {
            if (ma->mode == MOCK_CLOSE_ON_ALLOC) {
                close(ma->sock_fd);
                ma->sock_fd = -1;
                break;
            }
            TEST_ASSERT(next_slot < AHB_WSI_CLIENT_MAX_SLOTS);
            uint32_t stride = req.width * 4u;
            int mfd = make_memfd((size_t)stride * req.height);
            slot_memfds[next_slot] = mfd;

            struct lodos_ahb_msg rep = ahb_wsi_msg_init(AHB_OP_ALLOC_REPLY, req.req_id);
            rep.surface_id = req.surface_id;
            rep.slot_id = next_slot;
            rep.width = req.width;
            rep.height = req.height;
            rep.stride_bytes = stride;
            rep.drm_fourcc = req.drm_fourcc;
            rep.flags = AHB_WSI_FLAG_HAS_FD;
            TEST_ASSERT(ahb_wsi_send_msg(ma->sock_fd, &rep, &mfd, 1) == 0);
            next_slot++;
        } else if (req.opcode == AHB_OP_FREE_SLOT) {
            if (req.slot_id < AHB_WSI_CLIENT_MAX_SLOTS &&
                slot_memfds[req.slot_id] >= 0) {
                close(slot_memfds[req.slot_id]);
                slot_memfds[req.slot_id] = -1;
            }
        }
    }

    for (uint32_t i = 0; i < AHB_WSI_CLIENT_MAX_SLOTS; i++) {
        if (slot_memfds[i] >= 0) close(slot_memfds[i]);
    }
    if (ma->sock_fd >= 0) close(ma->sock_fd);
    return NULL;
}

/* Create per-test socket dir + listening socket; returns lfd and fills path. */
static int setup_listen(int k, char *dir, size_t dir_cap, char *path, size_t path_cap) {
    snprintf(dir, dir_cap, "/tmp/lodos-swap-%d-%d", (int)getpid(), k);
    (void)mkdir(dir, 0700);
    snprintf(path, path_cap, "%s/s", dir);
    unlink(path);

    int lfd = socket(AF_UNIX, SOCK_SEQPACKET | SOCK_CLOEXEC, 0);
    TEST_ASSERT(lfd >= 0);
    struct sockaddr_un sa;
    memset(&sa, 0, sizeof(sa));
    sa.sun_family = AF_UNIX;
    snprintf(sa.sun_path, sizeof(sa.sun_path), "%s", path);
    TEST_ASSERT(bind(lfd, (const struct sockaddr *)&sa, sizeof(sa)) == 0);
    TEST_ASSERT(listen(lfd, 1) == 0);
    return lfd;
}

static void test_no_env(void) {
    unsetenv("LODOS_AHB_WSI_SOCK");
    unsetenv("LODOS_ZERO_COPY");

    struct wsi_ahb_swap s;
    TEST_ASSERT(wsi_ahb_swap_create(&s, 1u, 64u, 32u, 3u) == 0);
    TEST_ASSERT(s.zero_copy == 0);
    TEST_ASSERT(s.sel.client == NULL);
    wsi_ahb_swap_destroy(&s); /* idempotent */
    wsi_ahb_swap_destroy(&s);
    g_passed++;
}

static void test_ok(void) {
    char dir[128], path[160];
    int lfd = setup_listen(1, dir, sizeof(dir), path, sizeof(path));

    struct mock_args ma = { .lfd = lfd, .sock_fd = -1, .mode = MOCK_NORMAL };
    pthread_t th;
    TEST_ASSERT(pthread_create(&th, NULL, mock_server_thread, &ma) == 0);

    setenv("LODOS_AHB_WSI_SOCK", path, 1);
    unsetenv("LODOS_ZERO_COPY");

    struct wsi_ahb_swap s;
    TEST_ASSERT(wsi_ahb_swap_create(&s, 7u, 64u, 32u, 3u) == 0);
    TEST_ASSERT(s.zero_copy == 1);
    TEST_ASSERT(s.n == 3u);
    TEST_ASSERT(s.sel.client != NULL);

    for (uint32_t i = 0; i < 3u; i++) {
        TEST_ASSERT(s.slots[i].fd >= 0);
        TEST_ASSERT(s.slots[i].stride_bytes >= 64u * 4u);
        size_t sz = (size_t)s.slots[i].stride_bytes * 32u;
        void *map = mmap(NULL, sz, PROT_READ | PROT_WRITE, MAP_SHARED,
                         s.slots[i].fd, 0);
        TEST_ASSERT(map != MAP_FAILED);
        memset(map, 0xA5, sz);
        TEST_ASSERT(munmap(map, sz) == 0);
    }

    wsi_ahb_swap_destroy(&s);
    TEST_ASSERT(pthread_join(th, NULL) == 0);

    unsetenv("LODOS_AHB_WSI_SOCK");
    close(lfd);
    unlink(path);
    rmdir(dir);
    g_passed++;
}

static void test_alloc_fail(void) {
    char dir[128], path[160];
    int lfd = setup_listen(2, dir, sizeof(dir), path, sizeof(path));

    struct mock_args ma = { .lfd = lfd, .sock_fd = -1, .mode = MOCK_CLOSE_ON_ALLOC };
    pthread_t th;
    TEST_ASSERT(pthread_create(&th, NULL, mock_server_thread, &ma) == 0);

    setenv("LODOS_AHB_WSI_SOCK", path, 1);
    unsetenv("LODOS_ZERO_COPY");

    struct wsi_ahb_swap s;
    TEST_ASSERT(wsi_ahb_swap_create(&s, 9u, 64u, 32u, 3u) == 0);
    TEST_ASSERT(s.zero_copy == 0);
    TEST_ASSERT(s.sel.client == NULL);

    wsi_ahb_swap_destroy(&s); /* idempotent */
    wsi_ahb_swap_destroy(&s);
    TEST_ASSERT(pthread_join(th, NULL) == 0);

    unsetenv("LODOS_AHB_WSI_SOCK");
    close(lfd);
    unlink(path);
    rmdir(dir);
    g_passed++;
}

int main(void) {
    test_no_env();
    test_ok();
    test_alloc_fail();
    printf("WSI_AHB_SWAP_TESTS OK %d\n", g_passed);
    return 0;
}
