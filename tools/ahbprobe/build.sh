#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Build ahbprobe for aarch64 Android (API 29) with NDK clang.
# Usage: sh tools/ahbprobe/build.sh (no args; outputs ./ahbprobe in this dir)
# Needs: pc (Android NDK clang via orch/env.sh)
set -e
cd "$(dirname "$0")"
. ../../orch/env.sh
aarch64-linux-android29-clang -O2 -Wall -Wextra -Wno-unused-parameter -o ahbprobe ahbprobe.c -landroid -ldl
echo built: "$(pwd)/ahbprobe"
