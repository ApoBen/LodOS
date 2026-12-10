#!/usr/bin/env bash
# Builds build/colortest/colortest.exe (mingw-w64, x86_64).
# Usage: bash tools/colortest/build.sh (no args; cross-compiles with /usr/bin/x86_64-w64-mingw32-gcc)
# Needs: pc (mingw-w64 toolchain)
set -euo pipefail
cd "$(dirname "$0")/../.."; mkdir -p build/colortest
/usr/bin/x86_64-w64-mingw32-gcc -O2 -o build/colortest/colortest.exe tools/colortest/colortest.c -ldxgi -luuid -static-libgcc -mwindows
