#!/usr/bin/env bash
# Purpose: Unit test for vk-bridge descriptor template codegen
# Usage: no args; compiles desc_template_test.c with stubs for undefined vkbc_* entry points
# Needs: gcc, Vulkan headers
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
set -euo pipefail
cd "$(dirname "$0")/../../.."

tmp="$(mktemp -d /tmp/lodos-desc-template.XXXXXX)"
trap 'rm -rf "$tmp"' EXIT
VKH=third_party/src/Vulkan-Headers
python3 native/vk-bridge/gen/gen.py "$VKH/registry/vk.xml" \
    native/vk-bridge/gen/cmds_icd.txt "$tmp/gen"
CFLAGS=(-O1 -g -fsanitize=address,undefined -pthread -ffunction-sections -fdata-sections
        -I "$VKH/include" -I "$tmp/gen" -I native/vk-bridge/gen -I native/vk-bridge/client)
cc "${CFLAGS[@]}" -c native/vk-bridge/test/desc_template_test.c -o "$tmp/test.o"

# icd.c references the vkbc_* client transport entry points, which this unit
# test does not link. Leaving them undefined makes GNU ld emit their PLT slots
# as R_X86_64_NONE relocations, and glibc's ld.so aborts at startup with
# "unexpected PLT reloc type 0x00" (lld keeps JUMP_SLOT instead, so the failure
# depends on which linker is first in PATH). Define inert stubs for them
# instead: the test never calls these paths, and the link stays complete and
# linker-independent.
nm -u "$tmp/test.o" | awk '$1 == "U" && $2 ~ /^vkbc_/ { print "void " $2 "(void) {}" }' > "$tmp/vkbc_stubs.c"
cc "${CFLAGS[@]}" "$tmp/test.o" "$tmp/vkbc_stubs.c" -Wl,--gc-sections -o "$tmp/test"
"$tmp/test"
