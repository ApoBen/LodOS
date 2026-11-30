// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
/* C11 guest client implementation for AHB-WSI over AF_UNIX SOCK_SEQPACKET. */
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include "ahb_wsi_client.h"

#include <errno.h>
#include <poll.h>
#include <stddef.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

int ahb_wsi_client_from_fd(struct ahb_wsi_client *c, int sock_fd) {
    if (!c || sock_fd < 0) return -EINVAL;
    memset(c, 0, sizeof(*c));
    c->sock_fd = sock_fd;
    c->next_req_id = 1u;
    c->max_slots = AHB_WSI_DEFAULT_MAX_SLOTS;
    return 0;
}

int ahb_wsi_client_connect(struct ahb_wsi_client *c, const char *path) {
    if (!c || !path || !path[0]) return -EINVAL;

    int fd = socket(AF_UNIX, SOCK_SEQPACKET | SOCK_CLOEXEC, 0);
    if (fd < 0) return -errno;

    struct sockaddr_un sa;
    memset(&sa, 0, sizeof(sa));
    sa.sun_family = AF_UNIX;

    socklen_t addr_len = 0;
    if (path[0] == '@') {
        size_t n = strlen(path + 1);
        if (n == 0 || n + 1 >= sizeof(sa.sun_path)) {
            close(fd);
            return -ENAMETOOLONG;
        }
        sa.sun_path[0] = '\0';
        memcpy(sa.sun_path + 1, path + 1, n);
        addr_len = (socklen_t)(offsetof(struct sockaddr_un, sun_path) + 1u + n);
    } else {
        size_t n = strlen(path);
        if (n >= sizeof(sa.sun_path)) {
            close(fd);
            return -ENAMETOOLONG;
        }
        memcpy(sa.sun_path, path, n + 1);
        addr_len = (socklen_t)(offsetof(struct sockaddr_un, sun_path) + n + 1u);
    }

    int rc;
    do {
        rc = connect(fd, (const struct sockaddr *)&sa, addr_len);
    } while (rc < 0 && errno == EINTR);

    if (rc < 0) {
        int err = -errno;
        close(fd);
        return err;
    }

    return ahb_wsi_client_from_fd(c, fd);
}

int ahb_wsi_client_hello(struct ahb_wsi_client *c, uint32_t desired_max_slots,
                         uint32_t *out_max_slots) {
    if (!c || c->sock_fd < 0) return -EINVAL;

    struct lodos_ahb_msg req = ahb_wsi_msg_init(AHB_OP_HELLO, c->next_req_id++);
    req.slot_id = desired_max_slots ? desired_max_slots : AHB_WSI_DEFAULT_MAX_SLOTS;
    req.drm_fourcc = AHB_WSI_DRM_FORMAT_ABGR8888;
    req.drm_modifier = AHB_WSI_DRM_FORMAT_MOD_LINEAR;

    int rc = ahb_wsi_send_msg(c->sock_fd, &req, NULL, 0);
    if (rc != 0) return rc;

    /* Wait for the host reply, but never hang: default 500 ms, tunable for tests. */
    unsigned hello_timeout_ms = 500u;
    const char *env_timeout = getenv("LODOS_AHB_HELLO_TIMEOUT_MS");
    if (env_timeout && env_timeout[0]) {
        char *endp = NULL;
        long v = strtol(env_timeout, &endp, 10);
        if (endp && *endp == '\0' && v >= 0 && v <= 600000L) {
            hello_timeout_ms = (unsigned)v;
        }
    }

    struct pollfd pfd = {
        .fd = c->sock_fd,
        .events = POLLIN,
        .revents = 0,
    };
    int prc;
    do {
        prc = poll(&pfd, 1, (int)hello_timeout_ms);
    } while (prc < 0 && errno == EINTR);

    if (prc == 0) return -ETIMEDOUT;
    if (prc < 0) return -errno;
    if ((pfd.revents & (POLLERR | POLLNVAL)) != 0 && (pfd.revents & POLLIN) == 0) {
        return -ECONNRESET;
    }

    struct lodos_ahb_msg rep;
    int rx_fds[AHB_WSI_MAX_FDS];
    int nfds = 0;
    rc = ahb_wsi_recv_msg(c->sock_fd, &rep, rx_fds, AHB_WSI_MAX_FDS, &nfds);
    if (rc == 0) return -ECONNRESET;
    if (rc < 0) return rc;

    if (rep.opcode != AHB_OP_HELLO || rep.status < 0) {
        for (int i = 0; i < nfds; i++) close(rx_fds[i]);
        return rep.status < 0 ? rep.status : -EPROTO;
    }

    c->max_slots = rep.slot_id ? rep.slot_id : AHB_WSI_DEFAULT_MAX_SLOTS;
    c->hello_ok = 1;
    if (out_max_slots) *out_max_slots = c->max_slots;
    return 0;
}

int ahb_wsi_client_alloc_slots(struct ahb_wsi_client *c, uint32_t surface_id, uint32_t n,
                               uint32_t width, uint32_t height, uint32_t drm_fourcc,
                               uint64_t drm_modifier, struct ahb_wsi_slot *out_slots) {
    if (!c || c->sock_fd < 0 || !out_slots || n == 0 || n > AHB_WSI_CLIENT_MAX_SLOTS) {
        return -EINVAL;
    }

    for (uint32_t i = 0; i < n; i++) {
        memset(&out_slots[i], 0, sizeof(out_slots[i]));
        out_slots[i].fd = -1;
    }

    uint32_t allocated = 0;
    for (uint32_t i = 0; i < n; i++) {
        struct lodos_ahb_msg req = ahb_wsi_msg_init(AHB_OP_ALLOC_SLOT, c->next_req_id++);
        req.surface_id = surface_id;
        req.width = width;
        req.height = height;
        req.drm_fourcc = drm_fourcc;
        req.drm_modifier = drm_modifier;

        int rc = ahb_wsi_send_msg(c->sock_fd, &req, NULL, 0);
        if (rc != 0) goto err_cleanup;

        struct lodos_ahb_msg rep;
        int rx_fds[AHB_WSI_MAX_FDS];
        int nfds = 0;
        rc = ahb_wsi_recv_msg(c->sock_fd, &rep, rx_fds, AHB_WSI_MAX_FDS, &nfds);
        if (rc == 0) rc = -ECONNRESET;
        if (rc < 0) goto err_cleanup;

        if (rep.opcode != AHB_OP_ALLOC_REPLY) {
            for (int k = 0; k < nfds; k++) close(rx_fds[k]);
            rc = -EPROTO;
            goto err_cleanup;
        }
        if (rep.status < 0) {
            for (int k = 0; k < nfds; k++) close(rx_fds[k]);
            rc = rep.status;
            goto err_cleanup;
        }
        if (nfds != 1 || rx_fds[0] < 0) {
            for (int k = 0; k < nfds; k++) close(rx_fds[k]);
            rc = -EPROTO;
            goto err_cleanup;
        }

        out_slots[i].fd = rx_fds[0];
        out_slots[i].slot_id = rep.slot_id;
        out_slots[i].width = rep.width;
        out_slots[i].height = rep.height;
        out_slots[i].stride_bytes = rep.stride_bytes;
        out_slots[i].drm_fourcc = rep.drm_fourcc;
        out_slots[i].drm_modifier = rep.drm_modifier;
        out_slots[i].host_owned = 0;
        allocated++;
        continue;

    err_cleanup:
        for (uint32_t j = 0; j < allocated; j++) {
            (void)ahb_wsi_client_free(c, surface_id, &out_slots[j]);
        }
        return rc;
    }

    return 0;
}

int ahb_wsi_client_present(struct ahb_wsi_client *c, uint32_t surface_id,
                           struct ahb_wsi_slot *slot, int acquire_fence_fd, uint32_t extra_flags) {
    if (!c || c->sock_fd < 0 || !slot || slot->fd < 0) return -EINVAL;
    if (slot->host_owned) return -EBUSY;

    struct lodos_ahb_msg msg = ahb_wsi_msg_init(AHB_OP_PRESENT, c->next_req_id++);
    msg.surface_id = surface_id;
    msg.slot_id = slot->slot_id;
    msg.width = slot->width;
    msg.height = slot->height;
    msg.stride_bytes = slot->stride_bytes;
    msg.drm_fourcc = slot->drm_fourcc;
    msg.drm_modifier = slot->drm_modifier;
    msg.flags = (extra_flags & ~AHB_WSI_FLAG_HAS_FD);

    int fds[1];
    int nfds = 0;
    if (acquire_fence_fd >= 0) {
        msg.flags |= AHB_WSI_FLAG_HAS_FD;
        fds[0] = acquire_fence_fd;
        nfds = 1;
    }

    int rc = ahb_wsi_send_msg(c->sock_fd, &msg, nfds ? fds : NULL, nfds);
    if (rc == 0) {
        slot->host_owned = 1;
    }
    return rc;
}

int ahb_wsi_client_wait_release(struct ahb_wsi_client *c, uint32_t *out_slot_id, int timeout_ms,
                                int *out_release_fence_fd, struct ahb_wsi_slot *slots,
                                uint32_t nslots) {
    if (!c || c->sock_fd < 0) return -EINVAL;
    if (out_release_fence_fd) *out_release_fence_fd = -1;

    struct pollfd pfd = {
        .fd = c->sock_fd,
        .events = POLLIN,
        .revents = 0,
    };
    int prc;
    do {
        prc = poll(&pfd, 1, timeout_ms);
    } while (prc < 0 && errno == EINTR);

    if (prc < 0) return -errno;
    if (prc == 0) return -ETIMEDOUT;
    if ((pfd.revents & (POLLERR | POLLNVAL)) != 0 && (pfd.revents & POLLIN) == 0) {
        return -ECONNRESET;
    }

    struct lodos_ahb_msg rep;
    int rx_fds[AHB_WSI_MAX_FDS];
    int nfds = 0;
    int rc = ahb_wsi_recv_msg(c->sock_fd, &rep, rx_fds, AHB_WSI_MAX_FDS, &nfds);
    if (rc == 0) return -ECONNRESET;
    if (rc < 0) return rc;

    if (rep.opcode != AHB_OP_RELEASE) {
        for (int i = 0; i < nfds; i++) close(rx_fds[i]);
        return -EPROTO;
    }

    if (slots) {
        for (uint32_t i = 0; i < nslots; i++) {
            if (slots[i].slot_id == rep.slot_id) {
                slots[i].host_owned = 0;
                break;
            }
        }
    }
    if (out_slot_id) *out_slot_id = rep.slot_id;

    if (rep.status < 0) {
        for (int i = 0; i < nfds; i++) close(rx_fds[i]);
        return rep.status;
    }

    if (nfds == 1) {
        if (out_release_fence_fd) {
            *out_release_fence_fd = rx_fds[0];
        } else {
            close(rx_fds[0]);
        }
    }
    return 0;
}

int ahb_wsi_client_free(struct ahb_wsi_client *c, uint32_t surface_id,
                        struct ahb_wsi_slot *slot) {
    if (!slot) return -EINVAL;

    int rc = 0;
    if (c && c->sock_fd >= 0 && slot->fd >= 0) {
        struct lodos_ahb_msg msg = ahb_wsi_msg_init(AHB_OP_FREE_SLOT, c->next_req_id++);
        msg.surface_id = surface_id;
        msg.slot_id = slot->slot_id;
        rc = ahb_wsi_send_msg(c->sock_fd, &msg, NULL, 0);
    }
    if (slot->fd >= 0) {
        close(slot->fd);
        slot->fd = -1;
    }
    slot->host_owned = 0;
    return rc;
}

void ahb_wsi_client_destroy(struct ahb_wsi_client *c) {
    if (!c) return;
    if (c->sock_fd >= 0) {
        close(c->sock_fd);
        c->sock_fd = -1;
    }
    c->hello_ok = 0;
}
