// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
#ifndef LODOS_FG_FLOW_REF_H
#define LODOS_FG_FLOW_REF_H

#include <stddef.h>

typedef struct {
    int cols, rows;
    int block_size;                 /* measured in quarter-resolution pixels */
    float *dx, *dy;                 /* motion in full-resolution pixels */
    float *confidence;              /* [0,1], including forward/backward check */
} FlowField;

/* Inputs are tightly packed, top-to-bottom RGBA8 images. Output blocks are on
 * the quarter-resolution grid. Returns 0 on success and -1 on invalid input
 * or allocation failure. Release successful output with flow_ref_free(). */
int flow_ref_estimate(const unsigned char *a, const unsigned char *b,
                      int width, int height, FlowField *out);
void flow_ref_free(FlowField *flow);

#endif
