#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
set -euo pipefail
cd "$(dirname "$0")/../../.."

tmp="$(mktemp -d /tmp/lodos-desc-template.XXXXXX)"
trap 'rm -rf "$tmp"' EXIT
VKH=third_party/src/Vulkan-Headers
python3 native/vk-bridge/gen/gen.py "$VKH/registry/vk.xml" \
    native/vk-bridge/gen/cmds_icd.txt "$tmp/gen"
cc -O1 -g -fsanitize=address,undefined -pthread -ffunction-sections -fdata-sections \
    -I "$VKH/include" -I "$tmp/gen" -I native/vk-bridge/gen -I native/vk-bridge/client \
    native/vk-bridge/test/desc_template_test.c -Wl,--gc-sections -Wl,--unresolved-symbols=ignore-all -o "$tmp/test"
"$tmp/test"
