#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Build vkprobe for aarch64 Android (API 29+) with NDK clang.
# Usage: tools/vkprobe/build.sh (no args; needs orch/env.sh for NDK paths)
# Needs: pc (NDK clang, no phone)
set -e
cd "$(dirname "$0")"
. ../../orch/env.sh
aarch64-linux-android29-clang -O2 -Wall -Wextra -Wno-unused-parameter -o vkprobe vkprobe.c -ldl
echo built: "$(pwd)/vkprobe"
