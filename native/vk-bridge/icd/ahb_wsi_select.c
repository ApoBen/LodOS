// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
/* Zero-copy path selection for AHB-WSI (step T245). */
#define _GNU_SOURCE
#include "ahb_wsi_select.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

int ahb_wsi_select(struct ahb_wsi_select_result *r) {
    memset(r, 0, sizeof(*r));

    /* Default to SHM if zero-copy disabled. */
    if (getenv("LODOS_ZERO_COPY") && strcmp(getenv("LODOS_ZERO_COPY"), "0") == 0) {
        r->path = AHB_PATH_SHM;
        r->reason = AHB_REASON_DISABLED;
        fprintf(stderr, "LODOS_WSI_PATH=shm reason=disabled\n");
        return 0;
    }

    /* Try zero-copy path if AHB_WSI_SOCK env is set. */
    const char *sock_path = getenv("LODOS_AHB_WSI_SOCK");
    if (!sock_path) {
        r->path = AHB_PATH_SHM;
        r->reason = AHB_REASON_NO_ENV;
        fprintf(stderr, "LODOS_WSI_PATH=shm reason=no_env\n");
        return 0;
    }

    /* Connect to socket. */
    struct ahb_wsi_client *client = calloc(1, sizeof(*client));
    if (!client) {
        r->path = AHB_PATH_SHM;
        r->reason = AHB_REASON_CONNECT_FAILED;
        fprintf(stderr, "LODOS_WSI_PATH=shm reason=connect_failed:ENOMEM\n");
        return 0;
    }

    int rc = ahb_wsi_client_connect(client, sock_path);
    if (rc < 0) {
        r->path = AHB_PATH_SHM;
        r->reason = AHB_REASON_CONNECT_FAILED;
        free(client);
        fprintf(stderr, "LODOS_WSI_PATH=shm reason=connect_failed:%s\n", strerror(-rc));
        return 0;
    }

    /* Try hello. */
    uint32_t max_slots = 0;
    rc = ahb_wsi_client_hello(client, AHB_WSI_DEFAULT_MAX_SLOTS, &max_slots);
    if (rc < 0) {
        r->path = AHB_PATH_SHM;
        r->reason = AHB_REASON_HELLO_FAILED;
        ahb_wsi_client_destroy(client);
        free(client);
        fprintf(stderr, "LODOS_WSI_PATH=shm reason=hello_failed\n");
        return -1;
    }

    /* Success: zero-copy path selected. */
    r->path = AHB_PATH_ZERO_COPY;
    r->reason = AHB_REASON_OK;
    r->client = client;
    fprintf(stderr, "LODOS_WSI_PATH=zero_copy reason=ok\n");
    return 0;
}

void ahb_wsi_select_result_destroy(struct ahb_wsi_select_result *r) {
    if (r && r->client) {
        ahb_wsi_client_destroy(r->client);
        free(r->client);
        r->client = NULL;
    }
}
