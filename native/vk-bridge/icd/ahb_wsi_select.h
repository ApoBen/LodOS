// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
/* Zero-copy path selection for AHB-WSI (step T245). */
#ifndef LODOS_AHB_WSI_SELECT_H
#define LODOS_AHB_WSI_SELECT_H

#include "ahb_wsi_client.h"
#include "ahb_wsi_proto.h"
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* Selected WSI path. */
enum ahb_wsi_path {
    AHB_PATH_ZERO_COPY,  /* Host gives us dmabuf memory via AHB */
    AHB_PATH_SHM,        /* Host gives us anonymous shm */
};

/* Reason string for path selection (human-readable). */
enum ahb_wsi_reason {
    AHB_REASON_DISABLED,       /* LODOS_ZERO_COPY=0 disables it */
    AHB_REASON_NO_ENV,         /* Neither env var set */
    AHB_REASON_CONNECT_FAILED, /* ahb_wsi_client_connect failed */
    AHB_REASON_HELLO_FAILED,   /* ahb_wsi_client_hello failed */
    AHB_REASON_OK,             /* Successfully connected and negotiated */
};

/* Result of path selection. */
struct ahb_wsi_select_result {
    enum ahb_wsi_path path;   /* AHB_PATH_ZERO_COPY or AHB_PATH_SHM */
    enum ahb_wsi_reason reason; /* Human-readable reason */
    struct ahb_wsi_client *client; /* Non-NULL on zero-copy success; caller owns */
};

/* Select WSI path based on LODOS_ZERO_COPY and LODOS_AHB_WSI_SOCK env vars.
 * Returns 0 on success, -errno on connect failure, -1 on hello failure (reason set).
 * On error, path = AHB_PATH_SHM, reason is set, and client is NULL.
 * Always prints one line to stderr: "LODOS_WSI_PATH=<zero_copy|shm> reason=<r>".
 * On success, caller owns the client (must call ahb_wsi_client_destroy on it). */
int ahb_wsi_select(struct ahb_wsi_select_result *r);

/* Free a select result (destroys client on zero-copy success). */
void ahb_wsi_select_result_destroy(struct ahb_wsi_select_result *r);

#ifdef __cplusplus
}
#endif

#endif
