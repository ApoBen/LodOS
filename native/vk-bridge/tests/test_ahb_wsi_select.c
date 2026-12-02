// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
/* C11 unit tests for ahb_wsi_select (step T245). */
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include "../icd/ahb_wsi_select.h"

#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <sys/stat.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <time.h>

static int g_passed = 0;

#define TEST_ASSERT(cond) do { \
    if (!(cond)) { \
        fprintf(stderr, "FAIL %s:%d: %s\n", __func__, __LINE__, #cond); \
        exit(1); \
    } \
} while (0)

enum mock_mode {
    MOCK_NORMAL = 0,
};

struct mock_args {
    int sock_fd;
    enum mock_mode mode;
};

static void *mock_server_thread(void *arg) {
    struct mock_args *ma = arg;
    int lfd = ma->sock_fd;
    ma->sock_fd = accept(lfd, NULL, NULL); /* serve the accepted conn, not the listen fd */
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
        }
    }

    if (ma->sock_fd >= 0) close(ma->sock_fd);
    return NULL;
}

static void *mock_hello_hang_thread(void *arg) {
    struct mock_args *ma = arg;
    int lfd = ma->sock_fd;
    ma->sock_fd = accept(lfd, NULL, NULL);
    if (ma->sock_fd < 0) return NULL;

    /* Accept the HELLO but never reply; the client must time out. */
    struct timespec ts = { .tv_sec = 2, .tv_nsec = 0 };
    nanosleep(&ts, NULL);

    close(ma->sock_fd);
    ma->sock_fd = -1;
    return NULL;
}

static void test_disabled(void) {
    /* Set LODOS_ZERO_COPY=0 and verify SHM path. */
    unsetenv("LODOS_AHB_WSI_SOCK");
    setenv("LODOS_ZERO_COPY", "0", 1);

    struct ahb_wsi_select_result r;
    int rc = ahb_wsi_select(&r);
    TEST_ASSERT(rc == 0);
    TEST_ASSERT(r.path == AHB_PATH_SHM);
    TEST_ASSERT(r.reason == AHB_REASON_DISABLED);
    TEST_ASSERT(r.client == NULL);
    ahb_wsi_select_result_destroy(&r);

    unsetenv("LODOS_ZERO_COPY");
    g_passed++;
}

static void test_no_env(void) {
    /* Verify default SHM path when no env vars set. */
    unsetenv("LODOS_ZERO_COPY");
    unsetenv("LODOS_AHB_WSI_SOCK");

    struct ahb_wsi_select_result r;
    int rc = ahb_wsi_select(&r);
    TEST_ASSERT(rc == 0);
    TEST_ASSERT(r.path == AHB_PATH_SHM);
    TEST_ASSERT(r.reason == AHB_REASON_NO_ENV);
    TEST_ASSERT(r.client == NULL);
    ahb_wsi_select_result_destroy(&r);

    g_passed++;
}

static void test_bad_path(void) {
    /* Verify SHM path for nonexistent socket. */
    setenv("LODOS_AHB_WSI_SOCK", "/tmp/nonexistent-lodos-ahb-wsi-test.sock", 1);
    unsetenv("LODOS_ZERO_COPY");

    struct ahb_wsi_select_result r;
    int rc = ahb_wsi_select(&r);
    TEST_ASSERT(rc == 0);
    TEST_ASSERT(r.path == AHB_PATH_SHM);
    TEST_ASSERT(r.reason == AHB_REASON_CONNECT_FAILED);
    TEST_ASSERT(r.client == NULL);
    ahb_wsi_select_result_destroy(&r);

    unsetenv("LODOS_AHB_WSI_SOCK");
    g_passed++;
}

static void test_socketpair_ok(void) {
    /* Verify zero-copy path when listening socket + mock server works. */
    char sock_dir[256];
    snprintf(sock_dir, sizeof(sock_dir), "/tmp/lodos-sel-%d", (int)getpid());
    TEST_ASSERT(mkdir(sock_dir, 0700) == 0);

    char sock_path[300];
    snprintf(sock_path, sizeof(sock_path), "%s/s", sock_dir);

    /* Create listening socket. */
    int lfd = socket(AF_UNIX, SOCK_SEQPACKET | SOCK_CLOEXEC, 0);
    TEST_ASSERT(lfd >= 0);
    struct sockaddr_un sa;
    memset(&sa, 0, sizeof(sa));
    sa.sun_family = AF_UNIX;
    size_t path_len = strlen(sock_path);
    TEST_ASSERT(path_len < sizeof(sa.sun_path));
    memcpy(sa.sun_path, sock_path, path_len + 1);
    TEST_ASSERT(bind(lfd, (const struct sockaddr *)&sa, sizeof(sa.sun_family) + path_len) == 0);
    TEST_ASSERT(listen(lfd, 1) == 0);

    /* Set env vars. */
    setenv("LODOS_AHB_WSI_SOCK", sock_path, 1);
    unsetenv("LODOS_ZERO_COPY");

    /* Start mock server thread that accepts connection. */
    struct mock_args ma = { .sock_fd = lfd, .mode = MOCK_NORMAL };
    pthread_t th;
    TEST_ASSERT(pthread_create(&th, NULL, mock_server_thread, &ma) == 0);

    /* Give mock thread time to accept. */
    struct timespec ts = { .tv_sec = 0, .tv_nsec = 10000000 }; /* 10ms */
    nanosleep(&ts, NULL);

    /* Now select should connect via the env var. */
    struct ahb_wsi_select_result r;
    int rc = ahb_wsi_select(&r);
    TEST_ASSERT(rc == 0);
    TEST_ASSERT(r.path == AHB_PATH_ZERO_COPY);
    TEST_ASSERT(r.reason == AHB_REASON_OK);
    TEST_ASSERT(r.client != NULL);

    ahb_wsi_select_result_destroy(&r);
    TEST_ASSERT(pthread_join(th, NULL) == 0);

    /* Cleanup. */
    close(lfd);
    unlink(sock_path);
    rmdir(sock_dir);
    unsetenv("LODOS_AHB_WSI_SOCK");
    g_passed++;
}

static void test_hello_timeout(void) {
    /* Host accepts but never answers OP_HELLO: must fall back to SHM, never hang. */
    char sock_dir[256];
    snprintf(sock_dir, sizeof(sock_dir), "/tmp/lodos-sel-to-%d", (int)getpid());
    TEST_ASSERT(mkdir(sock_dir, 0700) == 0);

    char sock_path[300];
    snprintf(sock_path, sizeof(sock_path), "%s/s", sock_dir);

    int lfd = socket(AF_UNIX, SOCK_SEQPACKET | SOCK_CLOEXEC, 0);
    TEST_ASSERT(lfd >= 0);
    struct sockaddr_un sa;
    memset(&sa, 0, sizeof(sa));
    sa.sun_family = AF_UNIX;
    size_t path_len = strlen(sock_path);
    TEST_ASSERT(path_len < sizeof(sa.sun_path));
    memcpy(sa.sun_path, sock_path, path_len + 1);
    TEST_ASSERT(bind(lfd, (const struct sockaddr *)&sa, sizeof(sa.sun_family) + path_len) == 0);
    TEST_ASSERT(listen(lfd, 1) == 0);

    setenv("LODOS_AHB_WSI_SOCK", sock_path, 1);
    setenv("LODOS_AHB_HELLO_TIMEOUT_MS", "200", 1);
    unsetenv("LODOS_ZERO_COPY");

    struct mock_args ma = { .sock_fd = lfd, .mode = MOCK_NORMAL };
    pthread_t th;
    TEST_ASSERT(pthread_create(&th, NULL, mock_hello_hang_thread, &ma) == 0);

    struct timespec ts = { .tv_sec = 0, .tv_nsec = 10000000 }; /* 10ms */
    nanosleep(&ts, NULL);

    struct timespec t0, t1;
    TEST_ASSERT(clock_gettime(CLOCK_MONOTONIC, &t0) == 0);
    struct ahb_wsi_select_result r;
    int rc = ahb_wsi_select(&r);
    TEST_ASSERT(clock_gettime(CLOCK_MONOTONIC, &t1) == 0);

    long elapsed_ms = (t1.tv_sec - t0.tv_sec) * 1000L + (t1.tv_nsec - t0.tv_nsec) / 1000000L;
    TEST_ASSERT(rc == 0);
    TEST_ASSERT(r.path == AHB_PATH_SHM);
    TEST_ASSERT(r.reason == AHB_REASON_HELLO_FAILED);
    TEST_ASSERT(r.client == NULL);
    TEST_ASSERT(elapsed_ms < 1000L);
    ahb_wsi_select_result_destroy(&r);

    TEST_ASSERT(pthread_join(th, NULL) == 0);
    close(lfd);
    unlink(sock_path);
    rmdir(sock_dir);
    unsetenv("LODOS_AHB_WSI_SOCK");
    unsetenv("LODOS_AHB_HELLO_TIMEOUT_MS");
    g_passed++;
}

int main(void) {
    test_disabled();
    test_no_env();
    test_bad_path();
    test_socketpair_ok();
    test_hello_timeout();
    printf("AHB_WSI_SELECT_TESTS OK %d\n", g_passed);
    return 0;
}
