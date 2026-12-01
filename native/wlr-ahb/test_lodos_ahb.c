// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
/* C11 unit tests for the AHB-WSI wlroots allocator vs an in-process mock
 * server thread (step T260-1). No GPU, no compositor. */
#ifndef WLR_USE_UNSTABLE
#define WLR_USE_UNSTABLE
#endif
#include "lodos_ahb.h"

#include "wsi_ahb_swap.h"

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
#include <unistd.h>
#include <wlr/interfaces/wlr_buffer.h>

static int g_passed = 0;

#define TEST_ASSERT(cond) do { \
    if (!(cond)) { \
        fprintf(stderr, "FAIL %s:%d: %s\n", __func__, __LINE__, #cond); \
        exit(1); \
    } \
} while (0)

/* ---- wlroots core stubs (real ones come from libwlroots) ---- */

void wlr_allocator_init(struct wlr_allocator *alloc,
                        const struct wlr_allocator_interface *impl,
                        uint32_t buffer_caps) {
    memset(alloc, 0, sizeof(*alloc));
    alloc->impl = impl;
    alloc->buffer_caps = buffer_caps;
}

void wlr_buffer_init(struct wlr_buffer *buffer,
                     const struct wlr_buffer_impl *impl,
                     int width, int height) {
    memset(buffer, 0, sizeof(*buffer));
    buffer->impl = impl;
    buffer->width = width;
    buffer->height = height;
}

struct wlr_buffer *wlr_allocator_create_buffer(struct wlr_allocator *alloc,
                                               int width, int height,
                                               const struct wlr_drm_format *format) {
    return alloc->impl->create_buffer(alloc, width, height, format);
}

/* ---- mock host server ---- */

struct mock_args {
    int lfd;      /* listening fd, mock accepts on it */
    int sock_fd;  /* accepted conn (-1 once closed) */
    int frees;    /* OP_FREE_SLOT messages received */
};

static int make_memfd(size_t sz) {
    int fd = (int)syscall(SYS_memfd_create, "lodos_ahb_mock", MFD_CLOEXEC);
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
        } else if (req.opcode == AHB_OP_PRESENT) {
            /* Release only the first slot: one queued release is enough for
             * the acquire test, and an empty client receive queue keeps the
             * socket close from resetting the pending FREE messages. */
            if (req.slot_id == 0u) {
                struct lodos_ahb_msg rep = ahb_wsi_msg_init(AHB_OP_RELEASE, req.req_id);
                rep.surface_id = req.surface_id;
                rep.slot_id = req.slot_id;
                (void)ahb_wsi_send_msg(ma->sock_fd, &rep, NULL, 0);
            }
        } else if (req.opcode == AHB_OP_FREE_SLOT) {
            ma->frees++;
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

static int setup_listen(int k, char *dir, size_t dir_cap, char *path, size_t path_cap) {
    snprintf(dir, dir_cap, "/tmp/lodos-wlr-ahb-%d-%d", (int)getpid(), k);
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

/* a-d: allocator lifecycle against one mock server. */
static void test_allocator_cycle(void) {
    char dir[128], path[160];
    int lfd = setup_listen(1, dir, sizeof(dir), path, sizeof(path));

    struct mock_args ma = { .lfd = lfd, .sock_fd = -1, .frees = 0 };
    pthread_t th;
    TEST_ASSERT(pthread_create(&th, NULL, mock_server_thread, &ma) == 0);

    setenv("LODOS_AHB_WSI_SOCK", path, 1);
    unsetenv("LODOS_ZERO_COPY");

    struct wlr_allocator *alloc = wlr_lodos_ahb_allocator_create(7u, 64, 64);
    TEST_ASSERT(alloc != NULL);
    TEST_ASSERT(alloc->buffer_caps == WLR_BUFFER_CAP_DMABUF);

    /* a. three slots, dmabuf attributes */
    struct wlr_buffer *bufs[3];
    for (uint32_t i = 0; i < 3u; i++) {
        bufs[i] = wlr_allocator_create_buffer(alloc, 64, 64, NULL);
        TEST_ASSERT(bufs[i] != NULL);
        struct wlr_dmabuf_attributes attr;
        TEST_ASSERT(bufs[i]->impl->get_dmabuf(bufs[i], &attr));
        TEST_ASSERT(attr.n_planes == 1);
        TEST_ASSERT(attr.fd[0] >= 0);
        TEST_ASSERT(attr.stride[0] >= 64u * 4u);
        TEST_ASSERT(attr.format == AHB_WSI_DRM_FORMAT_ABGR8888);
        TEST_ASSERT(attr.width == 64 && attr.height == 64);
    }
    TEST_ASSERT(bufs[0] != bufs[1]);
    TEST_ASSERT(bufs[1] != bufs[2]);
    TEST_ASSERT(bufs[0] != bufs[2]);
    printf("DMABUF ok\n");
    g_passed++;

    /* b. slot limit and size mismatch */
    TEST_ASSERT(wlr_allocator_create_buffer(alloc, 64, 64, NULL) == NULL);
    TEST_ASSERT(wlr_allocator_create_buffer(alloc, 32, 32, NULL) == NULL);
    printf("LIMIT ok\n");
    g_passed++;

    /* c. present all slots, then wait for the first host release */
    for (uint32_t i = 0; i < 3u; i++) {
        TEST_ASSERT(lodos_ahb_buffer_present(bufs[i], -1));
    }
    uint32_t idx = 99u;
    TEST_ASSERT(lodos_ahb_allocator_wait_release(alloc, 1000, &idx) == 0);
    TEST_ASSERT(idx == 0u);
    printf("PRESENT_RELEASE ok\n");
    g_passed++;

    /* d. buffers are released by wlroots first; slot fds die with the swap */
    for (uint32_t i = 0; i < 3u; i++) {
        bufs[i]->impl->destroy(bufs[i]);
    }
    alloc->impl->destroy(alloc);
    TEST_ASSERT(pthread_join(th, NULL) == 0);
    TEST_ASSERT(ma.frees == 3);
    printf("FREE ok\n");
    g_passed++;

    unsetenv("LODOS_AHB_WSI_SOCK");
    close(lfd);
    unlink(path);
    rmdir(dir);
}

/* e. no host: allocator creation falls back and returns NULL */
static void test_fallback(void) {
    unsetenv("LODOS_AHB_WSI_SOCK");
    unsetenv("LODOS_ZERO_COPY");

    FILE *tmp = tmpfile();
    TEST_ASSERT(tmp != NULL);
    int saved_fd = dup(fileno(stderr));
    TEST_ASSERT(saved_fd >= 0);
    TEST_ASSERT(dup2(fileno(tmp), fileno(stderr)) >= 0);

    struct wlr_allocator *alloc = wlr_lodos_ahb_allocator_create(1u, 64, 64);
    TEST_ASSERT(alloc == NULL);
    fflush(stderr);

    TEST_ASSERT(dup2(saved_fd, fileno(stderr)) >= 0);
    close(saved_fd);
    rewind(tmp);
    char log[4096] = {0};
    size_t got = fread(log, 1, sizeof(log) - 1, tmp);
    fclose(tmp);
    TEST_ASSERT(got > 0);
    TEST_ASSERT(strstr(log, "LODOS_WLR_AHB fallback") != NULL);
    /* Forward the captured log so callers watching stderr still see it. */
    fputs(log, stderr);

    printf("FALLBACK ok\n");
    g_passed++;
}

int main(void) {
    test_allocator_cycle();
    test_fallback();
    printf("LODOS_AHB_TESTS OK %d\n", g_passed);
    return 0;
}
