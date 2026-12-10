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

/* Expected slot byte after the B<->R swap done by wsi_ahb_swap_write (src row, byte i). */
static uint8_t expect_swapped(const uint8_t *src_row, uint32_t i) {
    static const uint32_t ch[4] = { 2, 1, 0, 3 };
    return src_row[(i & ~3u) + ch[i & 3u]];
}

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
    MOCK_WITHHOLD_RELEASE = 2,
    MOCK_PADDED_STRIDE = 3,
    MOCK_RELEASE_FENCE = 4, /* each PRESENT gets a RELEASE carrying a fence fd */
};

struct mock_args {
    int lfd;      /* listening fd, mock accepts on it */
    int sock_fd;  /* accepted conn (-1 once closed) */
    enum mock_mode mode;
    int releases_sent;  /* bumped after each RELEASE is queued (atomic) */
    int frees_seen;     /* FREE_SLOT msgs read by the host */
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
            if (ma->mode == MOCK_PADDED_STRIDE) {
                /* gralloc-style alignment: host pads the pitch to 256 bytes. */
                stride = (req.width * 4u + 255u) & ~255u;
            }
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
        } else if (req.opcode == AHB_OP_PRESENT) {
            /* Host-side present: immediately release the slot back, unless
             * the test asks us to withhold the release. */
            if (ma->mode == MOCK_RELEASE_FENCE) {
                int fence = make_memfd(4);
                struct lodos_ahb_msg rep = ahb_wsi_msg_init(AHB_OP_RELEASE, req.req_id);
                rep.surface_id = req.surface_id;
                rep.slot_id = req.slot_id;
                rep.flags = AHB_WSI_FLAG_HAS_FD;
                TEST_ASSERT(ahb_wsi_send_msg(ma->sock_fd, &rep, &fence, 1) == 0);
                close(fence);
                __atomic_fetch_add(&ma->releases_sent, 1, __ATOMIC_RELEASE);
            } else if (ma->mode != MOCK_WITHHOLD_RELEASE) {
                struct lodos_ahb_msg rep = ahb_wsi_msg_init(AHB_OP_RELEASE, req.req_id);
                rep.surface_id = req.surface_id;
                rep.slot_id = req.slot_id;
                /* Best effort: the client may already have closed on destroy. */
                (void)ahb_wsi_send_msg(ma->sock_fd, &rep, NULL, 0);
            }
        } else if (req.opcode == AHB_OP_FREE_SLOT) {
            ma->frees_seen++;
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

static void test_present_cycle(void) {
    char dir[128], path[160];
    int lfd = setup_listen(3, dir, sizeof(dir), path, sizeof(path));

    struct mock_args ma = { .lfd = lfd, .sock_fd = -1, .mode = MOCK_NORMAL };
    pthread_t th;
    TEST_ASSERT(pthread_create(&th, NULL, mock_server_thread, &ma) == 0);

    setenv("LODOS_AHB_WSI_SOCK", path, 1);
    unsetenv("LODOS_ZERO_COPY");

    struct wsi_ahb_swap s;
    TEST_ASSERT(wsi_ahb_swap_create(&s, 11u, 64u, 32u, 3u) == 0);
    TEST_ASSERT(s.zero_copy == 1);

    uint32_t got[3];
    for (uint32_t i = 0; i < 3u; i++) {
        int rfd = -2;
        TEST_ASSERT(wsi_ahb_swap_acquire(&s, 1000, &got[i], &rfd) == 0);
        TEST_ASSERT(rfd == -1);
        TEST_ASSERT(wsi_ahb_swap_present(&s, got[i], -1) == 0);
    }
    TEST_ASSERT(got[0] != got[1]);
    TEST_ASSERT(got[1] != got[2]);
    TEST_ASSERT(got[0] != got[2]);

    uint32_t idx = 99u;
    int rfd = -2;
    TEST_ASSERT(wsi_ahb_swap_acquire(&s, 1000, &idx, &rfd) == 0);
    TEST_ASSERT(idx < 3u);
    TEST_ASSERT(rfd == -1);
    printf("ACQ_AFTER_RELEASE idx=%u\n", idx);

    wsi_ahb_swap_destroy(&s);
    TEST_ASSERT(pthread_join(th, NULL) == 0);

    unsetenv("LODOS_AHB_WSI_SOCK");
    close(lfd);
    unlink(path);
    rmdir(dir);
    g_passed++;
}

static void test_acquire_timeout(void) {
    char dir[128], path[160];
    int lfd = setup_listen(4, dir, sizeof(dir), path, sizeof(path));

    struct mock_args ma = { .lfd = lfd, .sock_fd = -1, .mode = MOCK_WITHHOLD_RELEASE };
    pthread_t th;
    TEST_ASSERT(pthread_create(&th, NULL, mock_server_thread, &ma) == 0);

    setenv("LODOS_AHB_WSI_SOCK", path, 1);
    unsetenv("LODOS_ZERO_COPY");

    struct wsi_ahb_swap s;
    TEST_ASSERT(wsi_ahb_swap_create(&s, 13u, 64u, 32u, 3u) == 0);
    TEST_ASSERT(s.zero_copy == 1);

    for (uint32_t i = 0; i < 3u; i++) {
        uint32_t idx = 99u;
        int rfd = -2;
        TEST_ASSERT(wsi_ahb_swap_acquire(&s, 1000, &idx, &rfd) == 0);
        TEST_ASSERT(rfd == -1);
        TEST_ASSERT(wsi_ahb_swap_present(&s, idx, -1) == 0);
    }

    struct timespec t0, t1;
    TEST_ASSERT(clock_gettime(CLOCK_MONOTONIC, &t0) == 0);
    uint32_t idx = 99u;
    int rfd = -2;
    TEST_ASSERT(wsi_ahb_swap_acquire(&s, 200, &idx, &rfd) == -ETIMEDOUT);
    TEST_ASSERT(clock_gettime(CLOCK_MONOTONIC, &t1) == 0);
    TEST_ASSERT(rfd == -1);
    TEST_ASSERT(idx == 99u);

    long ms = (t1.tv_sec - t0.tv_sec) * 1000L +
              (t1.tv_nsec - t0.tv_nsec) / 1000000L;
    printf("ACQ_TIMEOUT ms=%ld\n", ms);

    wsi_ahb_swap_destroy(&s);
    TEST_ASSERT(pthread_join(th, NULL) == 0);

    unsetenv("LODOS_AHB_WSI_SOCK");
    close(lfd);
    unlink(path);
    rmdir(dir);
    g_passed++;
}

static void test_shm_notsup(void) {
    unsetenv("LODOS_AHB_WSI_SOCK");
    unsetenv("LODOS_ZERO_COPY");

    struct wsi_ahb_swap s;
    TEST_ASSERT(wsi_ahb_swap_create(&s, 17u, 64u, 32u, 3u) == 0);
    TEST_ASSERT(s.zero_copy == 0);

    uint32_t idx = 0u;
    int rfd = -1;
    TEST_ASSERT(wsi_ahb_swap_present(&s, 0u, -1) == -ENOTSUP);
    TEST_ASSERT(wsi_ahb_swap_acquire(&s, 10, &idx, &rfd) == -ENOTSUP);
    printf("NOTSUP_OK\n");

    wsi_ahb_swap_destroy(&s);
    g_passed++;
}

static void test_write_roundtrip(void) {
    char dir[128], path[160];
    int lfd = setup_listen(5, dir, sizeof(dir), path, sizeof(path));

    struct mock_args ma = { .lfd = lfd, .sock_fd = -1, .mode = MOCK_NORMAL };
    pthread_t th;
    TEST_ASSERT(pthread_create(&th, NULL, mock_server_thread, &ma) == 0);

    setenv("LODOS_AHB_WSI_SOCK", path, 1);
    unsetenv("LODOS_ZERO_COPY");

    struct wsi_ahb_swap s;
    TEST_ASSERT(wsi_ahb_swap_create(&s, 7u, 64u, 32u, 3u) == 0);
    TEST_ASSERT(s.zero_copy == 1);

    /* Fill 64*4-stride buffer: byte i of row r = (uint8_t)(r*7+i) */
    uint8_t *buf = malloc(64u * 4u * 32u);
    TEST_ASSERT(buf != NULL);
    for (uint32_t r = 0; r < 32u; r++) {
        for (uint32_t i = 0; i < 64u * 4u; i++) {
            buf[r * 64u * 4u + i] = (uint8_t)(r * 7 + i);
        }
    }

    /* Write into slot 1 */
    int wrc = wsi_ahb_swap_write(&s, 1u, buf, 64u * 4u, 32u);
    TEST_ASSERT(wrc == 0);

    /* Mmap slot 1 separately and verify all bytes */
    size_t slot_size = (size_t)s.slots[1].stride_bytes * 32u;
    uint8_t *verify = mmap(NULL, slot_size, PROT_READ, MAP_SHARED, s.slots[1].fd, 0);
    TEST_ASSERT(verify != MAP_FAILED);

    for (uint32_t r = 0; r < 32u; r++) {
        for (uint32_t i = 0; i < 64u * 4u; i++) {
            TEST_ASSERT(verify[r * s.slots[1].stride_bytes + i] == expect_swapped(buf + r * 64u * 4u, i));
        }
    }
    munmap(verify, slot_size);
    free(buf);

    printf("WRITE_ROUNDTRIP ok bytes=%u\n", 64u * 4u * 32u);

    wsi_ahb_swap_destroy(&s);
    TEST_ASSERT(pthread_join(th, NULL) == 0);

    unsetenv("LODOS_AHB_WSI_SOCK");
    close(lfd);
    unlink(path);
    rmdir(dir);
    g_passed++;
}

static void test_write_guards(void) {
    /* Case 1: shm-fallback swap -> write returns -ENOTSUP */
    unsetenv("LODOS_AHB_WSI_SOCK");
    unsetenv("LODOS_ZERO_COPY");

    struct wsi_ahb_swap s;
    TEST_ASSERT(wsi_ahb_swap_create(&s, 8u, 64u, 32u, 3u) == 0);
    TEST_ASSERT(s.zero_copy == 0);

    uint8_t buf[256];
    memset(buf, 0xAB, sizeof(buf));
    TEST_ASSERT(wsi_ahb_swap_write(&s, 0u, buf, 256u, 1u) == -ENOTSUP);
    wsi_ahb_swap_destroy(&s);

    /* Case 2: zero_copy swap with host-owned slot -> write returns -EBUSY */
    char dir[128], path[160];
    int lfd = setup_listen(6, dir, sizeof(dir), path, sizeof(path));

    struct mock_args ma = { .lfd = lfd, .sock_fd = -1, .mode = MOCK_WITHHOLD_RELEASE };
    pthread_t th;
    TEST_ASSERT(pthread_create(&th, NULL, mock_server_thread, &ma) == 0);

    setenv("LODOS_AHB_WSI_SOCK", path, 1);
    unsetenv("LODOS_ZERO_COPY");

    TEST_ASSERT(wsi_ahb_swap_create(&s, 9u, 64u, 32u, 3u) == 0);
    TEST_ASSERT(s.zero_copy == 1);

    /* Present slot 0 so it becomes host_owned */
    TEST_ASSERT(wsi_ahb_swap_present(&s, 0u, -1) == 0);
    TEST_ASSERT(s.slots[0].host_owned == 1);

    TEST_ASSERT(wsi_ahb_swap_write(&s, 0u, buf, 256u, 1u) == -EBUSY);

    wsi_ahb_swap_destroy(&s);
    TEST_ASSERT(pthread_join(th, NULL) == 0);

    unsetenv("LODOS_AHB_WSI_SOCK");
    close(lfd);
    unlink(path);
    rmdir(dir);
    printf("WRITE_GUARDS ok\n");
    g_passed++;
}

static void test_write_padded_stride(void) {
    char dir[128], path[160];
    int lfd = setup_listen(7, dir, sizeof(dir), path, sizeof(path));

    struct mock_args ma = { .lfd = lfd, .sock_fd = -1, .mode = MOCK_PADDED_STRIDE };
    pthread_t th;
    TEST_ASSERT(pthread_create(&th, NULL, mock_server_thread, &ma) == 0);

    setenv("LODOS_AHB_WSI_SOCK", path, 1);
    unsetenv("LODOS_ZERO_COPY");

    struct wsi_ahb_swap s;
    TEST_ASSERT(wsi_ahb_swap_create(&s, 21u, 50u, 8u, 3u) == 0);
    TEST_ASSERT(s.zero_copy == 1);

    /* Host pads a 200-byte row pitch up to 256 bytes. */
    TEST_ASSERT(s.slots[0].stride_bytes == 256u);
    TEST_ASSERT(s.map[0] != NULL);
    TEST_ASSERT(s.map_size[0] == 256u * 8u);

    const uint32_t src_stride = 50u * 4u; /* 200 */
    uint8_t *buf = malloc((size_t)src_stride * 8u);
    TEST_ASSERT(buf != NULL);
    for (uint32_t r = 0; r < 8u; r++) {
        for (uint32_t i = 0; i < src_stride; i++) {
            buf[r * src_stride + i] = (uint8_t)(r * 7 + i);
        }
    }

    TEST_ASSERT(wsi_ahb_swap_write(&s, 0u, buf, src_stride, 8u) == 0);

    /* Rows must land at the host pitch, not the source pitch. */
    size_t slot_size = (size_t)s.slots[0].stride_bytes * 8u;
    uint8_t *verify = mmap(NULL, slot_size, PROT_READ, MAP_SHARED,
                           s.slots[0].fd, 0);
    TEST_ASSERT(verify != MAP_FAILED);
    for (uint32_t r = 0; r < 8u; r++) {
        for (uint32_t i = 0; i < src_stride; i++) {
            TEST_ASSERT(verify[(size_t)r * 256u + i] == expect_swapped(buf + r * src_stride, i));
        }
    }
    TEST_ASSERT(munmap(verify, slot_size) == 0);
    free(buf);

    printf("WRITE_PADDED_STRIDE ok src_stride=%u host_stride=%u\n",
           src_stride, s.slots[0].stride_bytes);

    wsi_ahb_swap_destroy(&s);
    TEST_ASSERT(pthread_join(th, NULL) == 0);

    unsetenv("LODOS_AHB_WSI_SOCK");
    close(lfd);
    unlink(path);
    rmdir(dir);
    g_passed++;
}

static void test_destroy_drains_release(void) {
    char dir[128], path[160];
    int lfd = setup_listen(8, dir, sizeof(dir), path, sizeof(path));

    struct mock_args ma = { .lfd = lfd, .sock_fd = -1, .mode = MOCK_RELEASE_FENCE };
    pthread_t th;
    TEST_ASSERT(pthread_create(&th, NULL, mock_server_thread, &ma) == 0);

    setenv("LODOS_AHB_WSI_SOCK", path, 1);
    unsetenv("LODOS_ZERO_COPY");

    struct wsi_ahb_swap s;
    TEST_ASSERT(wsi_ahb_swap_create(&s, 23u, 64u, 32u, 3u) == 0);
    TEST_ASSERT(s.zero_copy == 1);

    for (uint32_t i = 0; i < 3u; i++) {
        TEST_ASSERT(wsi_ahb_swap_present(&s, i, -1) == 0);
    }

    /* Wait until the host has queued all 3 RELEASEs (with fence fds); never read them. */
    for (int i = 0; i < 5000 && __atomic_load_n(&ma.releases_sent, __ATOMIC_ACQUIRE) < 3; i++) {
        usleep(1000);
    }
    TEST_ASSERT(__atomic_load_n(&ma.releases_sent, __ATOMIC_ACQUIRE) == 3);

    wsi_ahb_swap_destroy(&s);
    TEST_ASSERT(pthread_join(th, NULL) == 0);
    TEST_ASSERT(ma.frees_seen == 3);

    unsetenv("LODOS_AHB_WSI_SOCK");
    close(lfd);
    unlink(path);
    rmdir(dir);
    printf("DESTROY_DRAIN ok\n");
    g_passed++;
}

static void test_wait_fence_bad_fd(void) {
    TEST_ASSERT(wsi_ahb_wait_fence(-1, 0) == 0);
    g_passed++;
}

static void test_wait_fence_timeout(void) {
    int p[2];
    TEST_ASSERT(pipe(p) == 0);
    TEST_ASSERT(wsi_ahb_wait_fence(p[0], 10) == -ETIME);
    close(p[0]);
    close(p[1]);
    g_passed++;
}

static void test_wait_fence_ready(void) {
    int p[2];
    TEST_ASSERT(pipe(p) == 0);
    TEST_ASSERT(write(p[1], "x", 1) == 1);
    TEST_ASSERT(wsi_ahb_wait_fence(p[0], 10) == 0);
    close(p[0]);
    close(p[1]);
    printf("WAIT_FENCE ok\n");
    g_passed++;
}

int main(void) {
    test_no_env();
    test_ok();
    test_alloc_fail();
    test_present_cycle();
    test_acquire_timeout();
    test_shm_notsup();
    test_write_roundtrip();
    test_write_guards();
    test_write_padded_stride();
    test_destroy_drains_release();
    test_wait_fence_bad_fd();
    test_wait_fence_timeout();
    test_wait_fence_ready();
    printf("WSI_AHB_SWAP_TESTS OK %d\n", g_passed);
    return 0;
}
