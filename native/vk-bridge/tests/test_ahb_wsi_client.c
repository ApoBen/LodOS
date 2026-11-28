// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
/* C11 unit tests for ahb_wsi_client vs an in-process mock server thread. */
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include "ahb_wsi_client.h"

#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/socket.h>
#include <sys/syscall.h>
#include <sys/un.h>
#include <unistd.h>

static int g_passed = 0;

#define TEST_ASSERT(cond) do { \
    if (!(cond)) { \
        fprintf(stderr, "FAIL %s:%d: %s\n", __func__, __LINE__, #cond); \
        exit(1); \
    } \
} while (0)

static int count_open_fds(void) {
    DIR *dp = opendir("/proc/self/fd");
    TEST_ASSERT(dp != NULL);
    int count = 0;
    while (readdir(dp) != NULL) count++;
    closedir(dp);
    return count;
}

static int make_memfd(size_t sz) {
    int fd = (int)syscall(SYS_memfd_create, "ahb_client_mock", MFD_CLOEXEC);
    TEST_ASSERT(fd >= 0);
    TEST_ASSERT(ftruncate(fd, (off_t)sz) == 0);
    return fd;
}

enum mock_mode {
    MOCK_NORMAL = 0,
    MOCK_CLOSE_MID_SESSION = 1,
    MOCK_HANG_AFTER_PRESENT = 2,
};

struct mock_args {
    int sock_fd;
    enum mock_mode mode;
    int presents_seen;
    uint8_t last_head[8];
};

static void *mock_server_thread(void *arg) {
    struct mock_args *ma = arg;
    int slot_memfds[3] = { -1, -1, -1 };
    uint32_t next_slot = 0;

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
            if (ma->mode == MOCK_CLOSE_MID_SESSION && next_slot == 1u) {
                close(ma->sock_fd);
                ma->sock_fd = -1;
                break;
            }
            TEST_ASSERT(next_slot < 3u);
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
        } else if (req.opcode == AHB_OP_PRESENT) {
            if (nfds == 1) close(fds[0]);
            if (ma->mode == MOCK_HANG_AFTER_PRESENT) {
                /* Wait until peer disconnects without sending OP_RELEASE. */
                struct lodos_ahb_msg dummy;
                int dfds[AHB_WSI_MAX_FDS];
                int dnf = 0;
                (void)ahb_wsi_recv_msg(ma->sock_fd, &dummy, dfds, AHB_WSI_MAX_FDS, &dnf);
                for (int k = 0; k < dnf; k++) close(dfds[k]);
                break;
            }
            TEST_ASSERT(req.slot_id < 3u && slot_memfds[req.slot_id] >= 0);
            TEST_ASSERT(lseek(slot_memfds[req.slot_id], 0, SEEK_SET) == 0);
            TEST_ASSERT(read(slot_memfds[req.slot_id], ma->last_head, 8) == 8);
            ma->presents_seen++;

            int pfd[2];
            TEST_ASSERT(pipe2(pfd, O_CLOEXEC) == 0);
            TEST_ASSERT(write(pfd[1], "OK", 2) == 2);
            close(pfd[1]);

            struct lodos_ahb_msg rel = ahb_wsi_msg_init(AHB_OP_RELEASE, req.req_id);
            rel.surface_id = req.surface_id;
            rel.slot_id = req.slot_id;
            rel.flags = AHB_WSI_FLAG_HAS_FD;
            TEST_ASSERT(ahb_wsi_send_msg(ma->sock_fd, &rel, &pfd[0], 1) == 0);
            close(pfd[0]);
        } else if (req.opcode == AHB_OP_FREE_SLOT) {
            if (req.slot_id < 3u && slot_memfds[req.slot_id] >= 0) {
                close(slot_memfds[req.slot_id]);
                slot_memfds[req.slot_id] = -1;
            }
        }
    }

    for (int i = 0; i < 3; i++) {
        if (slot_memfds[i] >= 0) close(slot_memfds[i]);
    }
    if (ma->sock_fd >= 0) close(ma->sock_fd);
    return NULL;
}

static void test_full_cycle_and_fd_leak_check(void) {
    int fds_before = count_open_fds();

    int sv[2];
    TEST_ASSERT(ahb_wsi_seqpacket_pair(sv) == 0);

    struct mock_args ma = { .sock_fd = sv[1], .mode = MOCK_NORMAL };
    pthread_t th;
    TEST_ASSERT(pthread_create(&th, NULL, mock_server_thread, &ma) == 0);

    struct ahb_wsi_client cli;
    TEST_ASSERT(ahb_wsi_client_from_fd(&cli, sv[0]) == 0);

    uint32_t max_slots = 0;
    TEST_ASSERT(ahb_wsi_client_hello(&cli, 3u, &max_slots) == 0);
    TEST_ASSERT(max_slots == 3u);

    struct ahb_wsi_slot slots[3];
    TEST_ASSERT(ahb_wsi_client_alloc_slots(&cli, 10u, 3u, 16u, 16u, AHB_WSI_DRM_FORMAT_ABGR8888,
                                           AHB_WSI_DRM_FORMAT_MOD_LINEAR, slots) == 0);

    for (uint32_t frame = 0; frame < 6u; frame++) {
        uint32_t idx = frame % 3u;
        size_t sz = (size_t)slots[idx].stride_bytes * slots[idx].height;
        void *map = mmap(NULL, sz, PROT_READ | PROT_WRITE, MAP_SHARED, slots[idx].fd, 0);
        TEST_ASSERT(map != MAP_FAILED);
        uint8_t pat[8] = { (uint8_t)frame, 0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0x11, 0x22 };
        memcpy(map, pat, sizeof(pat));
        munmap(map, sz);

        int acq[2];
        TEST_ASSERT(pipe2(acq, O_CLOEXEC) == 0);
        close(acq[1]);
        TEST_ASSERT(ahb_wsi_client_present(&cli, 10u, &slots[idx], acq[0], 0u) == 0);
        close(acq[0]);
        TEST_ASSERT(slots[idx].host_owned == 1);

        uint32_t rel_slot = 999u;
        int rel_fd = -1;
        TEST_ASSERT(ahb_wsi_client_wait_release(&cli, &rel_slot, 2000, &rel_fd, slots, 3u) == 0);
        TEST_ASSERT(rel_slot == slots[idx].slot_id);
        TEST_ASSERT(slots[idx].host_owned == 0);
        TEST_ASSERT(rel_fd >= 0);
        char ok[4] = {0};
        TEST_ASSERT(read(rel_fd, ok, 2) == 2);
        TEST_ASSERT(memcmp(ok, "OK", 2) == 0);
        close(rel_fd);
    }

    for (uint32_t i = 0; i < 3u; i++) {
        TEST_ASSERT(ahb_wsi_client_free(&cli, 10u, &slots[i]) == 0);
    }
    ahb_wsi_client_destroy(&cli);
    TEST_ASSERT(pthread_join(th, NULL) == 0);
    TEST_ASSERT(ma.presents_seen == 6);

    int fds_after = count_open_fds();
    TEST_ASSERT(fds_before == fds_after);
    g_passed++;
}

static void test_server_closes_mid_session_no_leak(void) {
    int fds_before = count_open_fds();

    int sv[2];
    TEST_ASSERT(ahb_wsi_seqpacket_pair(sv) == 0);
    struct mock_args ma = { .sock_fd = sv[1], .mode = MOCK_CLOSE_MID_SESSION };
    pthread_t th;
    TEST_ASSERT(pthread_create(&th, NULL, mock_server_thread, &ma) == 0);

    struct ahb_wsi_client cli;
    TEST_ASSERT(ahb_wsi_client_from_fd(&cli, sv[0]) == 0);
    TEST_ASSERT(ahb_wsi_client_hello(&cli, 3u, NULL) == 0);

    struct ahb_wsi_slot slots[3];
    int rc = ahb_wsi_client_alloc_slots(&cli, 20u, 3u, 16u, 16u, AHB_WSI_DRM_FORMAT_ABGR8888,
                                        AHB_WSI_DRM_FORMAT_MOD_LINEAR, slots);
    TEST_ASSERT(rc < 0);
    ahb_wsi_client_destroy(&cli);
    TEST_ASSERT(pthread_join(th, NULL) == 0);

    TEST_ASSERT(count_open_fds() == fds_before);
    g_passed++;
}

static void test_wait_release_timeout(void) {
    int fds_before = count_open_fds();

    int sv[2];
    TEST_ASSERT(ahb_wsi_seqpacket_pair(sv) == 0);
    struct mock_args ma = { .sock_fd = sv[1], .mode = MOCK_HANG_AFTER_PRESENT };
    pthread_t th;
    TEST_ASSERT(pthread_create(&th, NULL, mock_server_thread, &ma) == 0);

    struct ahb_wsi_client cli;
    TEST_ASSERT(ahb_wsi_client_from_fd(&cli, sv[0]) == 0);
    TEST_ASSERT(ahb_wsi_client_hello(&cli, 1u, NULL) == 0);

    struct ahb_wsi_slot slot;
    TEST_ASSERT(ahb_wsi_client_alloc_slots(&cli, 30u, 1u, 8u, 8u, AHB_WSI_DRM_FORMAT_ABGR8888,
                                           AHB_WSI_DRM_FORMAT_MOD_LINEAR, &slot) == 0);
    TEST_ASSERT(ahb_wsi_client_present(&cli, 30u, &slot, -1, 0u) == 0);

    uint32_t out_slot = 0;
    int rel_fd = -1;
    int rc = ahb_wsi_client_wait_release(&cli, &out_slot, 25, &rel_fd, &slot, 1u);
    TEST_ASSERT(rc == -ETIMEDOUT);
    TEST_ASSERT(rel_fd == -1);

    (void)ahb_wsi_client_free(&cli, 30u, &slot);
    ahb_wsi_client_destroy(&cli);
    TEST_ASSERT(pthread_join(th, NULL) == 0);
    TEST_ASSERT(count_open_fds() == fds_before);
    g_passed++;
}

static void test_connect_unix_path_and_missing_path(void) {
    struct ahb_wsi_client cli;
    TEST_ASSERT(ahb_wsi_client_connect(&cli, "/tmp/nonexistent-lodos-ahb-wsi-test.sock") < 0);

    char sock_path[64];
    snprintf(sock_path, sizeof(sock_path), "/tmp/lodos-ahb-cli-%d.sock", (int)getpid());
    unlink(sock_path);

    int lfd = socket(AF_UNIX, SOCK_SEQPACKET | SOCK_CLOEXEC, 0);
    TEST_ASSERT(lfd >= 0);
    struct sockaddr_un sa;
    memset(&sa, 0, sizeof(sa));
    sa.sun_family = AF_UNIX;
    snprintf(sa.sun_path, sizeof(sa.sun_path), "%s", sock_path);
    TEST_ASSERT(bind(lfd, (const struct sockaddr *)&sa, sizeof(sa)) == 0);
    TEST_ASSERT(listen(lfd, 2) == 0);

    TEST_ASSERT(ahb_wsi_client_connect(&cli, sock_path) == 0);
    int srv_fd = accept4(lfd, NULL, NULL, SOCK_CLOEXEC);
    TEST_ASSERT(srv_fd >= 0);

    struct mock_args ma = { .sock_fd = srv_fd, .mode = MOCK_NORMAL };
    pthread_t th;
    TEST_ASSERT(pthread_create(&th, NULL, mock_server_thread, &ma) == 0);

    uint32_t max_slots = 0;
    TEST_ASSERT(ahb_wsi_client_hello(&cli, 2u, &max_slots) == 0);
    TEST_ASSERT(max_slots == 3u);

    ahb_wsi_client_destroy(&cli);
    TEST_ASSERT(pthread_join(th, NULL) == 0);
    close(lfd);
    unlink(sock_path);
    g_passed++;
}

int main(void) {
    test_full_cycle_and_fd_leak_check();
    test_server_closes_mid_session_no_leak();
    test_wait_release_timeout();
    test_connect_unix_path_and_missing_path();
    printf("AHB_WSI_CLIENT_TESTS OK %d\n", g_passed);
    return 0;
}
