// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
/* T268 (T260-2): wlroots gles2 renders INTO a slot buffer from
 * wlr_lodos_ahb_allocator with zero copy. Slots are udmabuf-wrapped memfds
 * (real dmabufs, EGL-importable); the in-process mock host reads the memfd
 * back on PRESENT. Needs a real GPU (/dev/dri/renderD128); software GL is
 * rejected, never a fallback. */
#ifndef WLR_USE_UNSTABLE
#define WLR_USE_UNSTABLE
#endif
#include "lodos_ahb.h"

#include "wsi_ahb_swap.h"

#include <GLES2/gl2.h>
#include <fcntl.h>
#include <linux/udmabuf.h>
#include <pthread.h>
#include <render/egl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/un.h>
#include <unistd.h>
#include <wlr/render/gles2.h>
#include <wlr/render/pass.h>
#include <wlr/render/wlr_renderer.h>
#include <wlr/types/wlr_buffer.h>

#define BUF_W 64
#define BUF_H 64
#define PX_X 32
#define PX_Y 32

#define TEST_ASSERT(cond) do { \
    if (!(cond)) { \
        fprintf(stderr, "FAIL %s:%d: %s\n", __func__, __LINE__, #cond); \
        exit(1); \
    } \
} while (0)

/* ---- mock host server: slots are udmabufs over sealed memfds ---- */

struct mock_args {
    int lfd;
    int sock_fd;
    int present_ok;      /* 1 once PRESENT pixel matched red */
    int frees;
};

static int make_slot_memfd(size_t sz, uint8_t **map_out, int *dmabuf_out) {
    int mfd = (int)syscall(SYS_memfd_create, "lodos_ahb_render",
                           MFD_CLOEXEC | MFD_ALLOW_SEALING);
    TEST_ASSERT(mfd >= 0);
    TEST_ASSERT(ftruncate(mfd, (off_t)sz) == 0);
    TEST_ASSERT(fcntl(mfd, F_ADD_SEALS, F_SEAL_SHRINK) == 0);

    int ufd = open("/dev/udmabuf", O_RDWR | O_CLOEXEC);
    TEST_ASSERT(ufd >= 0);
    struct udmabuf_create uc = {
        .memfd = (uint32_t)mfd,
        .flags = UDMABUF_FLAGS_CLOEXEC,
        .offset = 0,
        .size = (uint64_t)sz,
    };
    int dfd = ioctl(ufd, UDMABUF_CREATE, &uc);
    TEST_ASSERT(dfd >= 0);
    close(ufd);

    void *m = mmap(NULL, sz, PROT_READ, MAP_SHARED, mfd, 0);
    TEST_ASSERT(m != MAP_FAILED);
    *map_out = m;
    *dmabuf_out = dfd;
    return mfd;
}

static void *mock_server_thread(void *arg) {
    struct mock_args *ma = arg;
    int slot_memfds[AHB_WSI_CLIENT_MAX_SLOTS];
    uint8_t *slot_maps[AHB_WSI_CLIENT_MAX_SLOTS];
    size_t slot_sizes[AHB_WSI_CLIENT_MAX_SLOTS];
    uint32_t next_slot = 0;

    for (uint32_t i = 0; i < AHB_WSI_CLIENT_MAX_SLOTS; i++) {
        slot_memfds[i] = -1;
        slot_maps[i] = NULL;
        slot_sizes[i] = 0;
    }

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
            size_t sz = (size_t)stride * req.height;
            int dfd = -1;
            slot_memfds[next_slot] = make_slot_memfd(sz, &slot_maps[next_slot], &dfd);
            slot_sizes[next_slot] = sz;

            struct lodos_ahb_msg rep = ahb_wsi_msg_init(AHB_OP_ALLOC_REPLY, req.req_id);
            rep.surface_id = req.surface_id;
            rep.slot_id = next_slot;
            rep.width = req.width;
            rep.height = req.height;
            rep.stride_bytes = stride;
            rep.drm_fourcc = req.drm_fourcc;
            rep.flags = AHB_WSI_FLAG_HAS_FD;
            TEST_ASSERT(ahb_wsi_send_msg(ma->sock_fd, &rep, &dfd, 1) == 0);
            close(dfd);
            next_slot++;
        } else if (req.opcode == AHB_OP_PRESENT) {
            uint32_t s = req.slot_id;
            TEST_ASSERT(s < AHB_WSI_CLIENT_MAX_SLOTS && slot_maps[s] != NULL);
            uint32_t stride = BUF_W * 4u;
            const uint8_t *px = slot_maps[s] + PX_Y * stride + PX_X * 4u;
            printf("ZERO_COPY_RENDER_OK px=%u,%u,%u,%u\n", px[0], px[1], px[2], px[3]);
            if (px[0] == 255 && px[1] == 0 && px[2] == 0 && px[3] == 255) {
                ma->present_ok = 1;
            } else {
                printf("ZERO_COPY_RENDER_BAD px=%u,%u,%u,%u\n", px[0], px[1], px[2], px[3]);
            }
            /* No RELEASE: an unread message in the client queue makes its
             * socket close reset our pending FREE_SLOTs (see test_lodos_ahb.c). */
        } else if (req.opcode == AHB_OP_FREE_SLOT) {
            ma->frees++;
            if (req.slot_id < AHB_WSI_CLIENT_MAX_SLOTS && slot_memfds[req.slot_id] >= 0) {
                munmap(slot_maps[req.slot_id], slot_sizes[req.slot_id]);
                close(slot_memfds[req.slot_id]);
                slot_memfds[req.slot_id] = -1;
                slot_maps[req.slot_id] = NULL;
            }
        }
    }

    for (uint32_t i = 0; i < AHB_WSI_CLIENT_MAX_SLOTS; i++) {
        if (slot_memfds[i] >= 0) {
            munmap(slot_maps[i], slot_sizes[i]);
            close(slot_memfds[i]);
        }
    }
    if (ma->sock_fd >= 0) close(ma->sock_fd);
    return NULL;
}

static int setup_listen(char *dir, size_t dir_cap, char *path, size_t path_cap) {
    snprintf(dir, dir_cap, "/tmp/lodos-wlr-ahb-render-%d", (int)getpid());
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

int main(void) {
    /* 1. GPU renderer on the render node; software GL is a hard failure. */
    int drm_fd = open("/dev/dri/renderD128", O_RDWR | O_CLOEXEC);
    if (drm_fd < 0) {
        fprintf(stderr, "NO_GPU: cannot open /dev/dri/renderD128\n");
        return 1;
    }
    struct wlr_renderer *renderer = wlr_gles2_renderer_create_with_drm_fd(drm_fd);
    if (!renderer) {
        fprintf(stderr, "RENDERER_CREATE_FAILED\n");
        return 1;
    }
    struct wlr_egl *egl = wlr_gles2_renderer_get_egl(renderer);
    struct wlr_egl_context prev_ctx;
    TEST_ASSERT(wlr_egl_make_current(egl, &prev_ctx));
    const char *gl_renderer = (const char *)glGetString(GL_RENDERER);
    printf("GL_RENDERER=%s\n", gl_renderer ? gl_renderer : "(null)");
    if (!gl_renderer || strcasestr(gl_renderer, "llvmpipe") ||
        strcasestr(gl_renderer, "softpipe") || strcasestr(gl_renderer, "swiftshader")) {
        fprintf(stderr, "SW_RENDERER: refusing software GL\n");
        return 1;
    }
    TEST_ASSERT(wlr_egl_restore_context(&prev_ctx));

    /* 2. Host + zero-copy allocator on a mock socket. */
    char dir[128], path[160];
    int lfd = setup_listen(dir, sizeof(dir), path, sizeof(path));
    struct mock_args ma = { .lfd = lfd, .sock_fd = -1, .present_ok = 0, .frees = 0 };
    pthread_t th;
    TEST_ASSERT(pthread_create(&th, NULL, mock_server_thread, &ma) == 0);

    setenv("LODOS_AHB_WSI_SOCK", path, 1);
    unsetenv("LODOS_ZERO_COPY");
    struct wlr_allocator *alloc = wlr_lodos_ahb_allocator_create(7u, BUF_W, BUF_H);
    TEST_ASSERT(alloc != NULL);

    /* 3. Render solid red into slot 0. */
    struct wlr_buffer *buf = wlr_allocator_create_buffer(alloc, BUF_W, BUF_H, NULL);
    TEST_ASSERT(buf != NULL);

    struct wlr_buffer_pass_options opts = {0};
    struct wlr_render_pass *pass = wlr_renderer_begin_buffer_pass(renderer, buf, &opts);
    TEST_ASSERT(pass != NULL);
    struct wlr_render_rect_options ro = {
        .box = { .x = 0, .y = 0, .width = BUF_W, .height = BUF_H },
        .color = { .r = 1.0f, .g = 0.0f, .b = 0.0f, .a = 1.0f },
    };
    wlr_render_pass_add_rect(pass, &ro);
    TEST_ASSERT(wlr_render_pass_submit(pass));

    /* submit only flushes; finish so the host reads completed GPU writes. */
    TEST_ASSERT(wlr_egl_make_current(egl, &prev_ctx));
    glFinish();
    TEST_ASSERT(wlr_egl_restore_context(&prev_ctx));
    printf("ZERO_COPY_PRESENT sync=cpu\n");

    /* 4. Present; host checks pixel (32,32) on PRESENT and releases slot 0. */
    TEST_ASSERT(lodos_ahb_buffer_present(buf, -1));
    /* Slot 0 is host-owned now, so the acquire must hand out a free slot. */
    uint32_t idx = 0u;
    TEST_ASSERT(lodos_ahb_allocator_wait_release(alloc, 1000, &idx) == 0);
    TEST_ASSERT(idx != 0u);

    /* 5. Teardown: buffers, renderer, allocator (sends FREE), then host. */
    wlr_buffer_drop(buf);
    wlr_renderer_destroy(renderer);
    alloc->impl->destroy(alloc);
    TEST_ASSERT(pthread_join(th, NULL) == 0);
    TEST_ASSERT(ma.frees == 3);

    unsetenv("LODOS_AHB_WSI_SOCK");
    close(lfd);
    unlink(path);
    rmdir(dir);
    close(drm_fd);

    if (!ma.present_ok) {
        fprintf(stderr, "FAIL: slot pixel is not red\n");
        return 1;
    }
    printf("LODOS_AHB_RENDER_TESTS OK 1\n");
    return 0;
}
