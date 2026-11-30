// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
/* T255 unity build: pull the AHB-WSI helper sources into the ICD translation
 * unit so existing build lines that compile only icd.c keep working. */
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif

#include "ahb_wsi_proto.c"
#include "ahb_wsi_client.c"
#include "ahb_wsi_select.c"
#include "wsi_ahb_swap.c"
