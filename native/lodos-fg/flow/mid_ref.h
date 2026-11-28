// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
#ifndef LODOS_FG_MID_REF_H
#define LODOS_FG_MID_REF_H

#include "flow_ref.h"

/* Reconstruct t=0.5 from two tightly packed RGBA8 frames. The flow fields
 * are A->B and B->A. Low-confidence or out-of-bounds samples fall back to
 * a 50/50 pixel blend; scene cuts therefore remain well-defined. */
int mid_ref_reconstruct(const unsigned char *a, const unsigned char *b,
                        int width, int height, const FlowField *forward,
                        const FlowField *backward, float confidence_threshold,
                        unsigned char *mid, unsigned char *fallback_mask);

#endif
