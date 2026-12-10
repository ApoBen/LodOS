#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Purpose: Build turnipprobe for Android aarch64 (compiles fill.comp to SPIR-V, embeds it, builds turnipprobe.c).
# Usage: bash tools/turnipprobe/build.sh (no args; outputs tools/turnipprobe/turnipprobe and fill_spv.h)
# Needs: pc (Android NDK clang + glslc via orch/env.sh)
set -euo pipefail
cd "$(dirname "$0")/../.."
source orch/env.sh
CLANG="$ANDROID_NDK/toolchains/llvm/prebuilt/linux-x86_64/bin/aarch64-linux-android31-clang"
GLSLC=/usr/bin/glslc
"$GLSLC" --target-env=vulkan1.1 -O -o /tmp/turnipprobe-fill.spv tools/turnipprobe/fill.comp
python3 - <<'PY'
import struct
data = open('/tmp/turnipprobe-fill.spv', 'rb').read()
words = struct.unpack('<%dI' % (len(data) // 4), data)
with open('tools/turnipprobe/fill_spv.h', 'w') as f:
    f.write('static const uint32_t fill_spv[] = {\n')
    for i in range(0, len(words), 8):
        f.write('    ' + ', '.join('0x%08xu' % x for x in words[i:i+8]) + ',\n')
    f.write('};\n')
PY
mkdir -p tools/turnipprobe
"$CLANG" -std=c11 -O2 -Wall -Wextra -Werror -Itools/turnipprobe tools/turnipprobe/turnipprobe.c -ldl -o tools/turnipprobe/turnipprobe
