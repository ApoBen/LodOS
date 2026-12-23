#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Usage: tools/dx12test/build.sh   Output: build/dx12test/dx12test.exe
# Needs: clang++ and the mingw-w64 C toolchain (headers and linker). MINGW_ROOT: root it is installed in (default /).
# A linker of another rootfs can be run by hand on build/dx12test/dx12test.o.
set -euo pipefail
cd "$(dirname "$0")/../.."; mkdir -p build/dx12test; O=build/dx12test
clang++ --target=x86_64-w64-mingw32 -nostdinc++ -isystem "${MINGW_ROOT:-}/usr/x86_64-w64-mingw32/include" -O2 \
  -fno-exceptions -fno-rtti -fno-threadsafe-statics -c tools/dx12test/dx12test.cpp -o $O/dx12test.o
[ -n "${COMPILE_ONLY:-}" ] || x86_64-w64-mingw32-gcc -s -static -mwindows -o $O/dx12test.exe $O/dx12test.o -ld3d12 -ldxgi -ld3dcompiler
