#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# TABLET S4 Hangover ARM64EC wine smoke test: install T195 debs in tablet guest, run x86_64 hello.exe via FEX
set -euo pipefail
export LC_ALL=C
cd /mnt/SSD/LodOS

source scripts/tablet-guest-lib.sh

HELLO_EXE=build/win/hello.exe
test -f "$HELLO_EXE" || { echo "hello.exe not found at $HELLO_EXE"; exit 1; }

# Verify hangover debs exist (glob avoids hardcoded filenames)
shopt -s nullglob
DEBS=(build/hangover/extract/hangover-*.deb)
[ ${#DEBS[@]} -gt 0 ] || { echo "No hangover debs found"; exit 1; }

# 1. Prepare tablet guest rootfs
lodos_guest_prepare

# 2. Push hello.exe + debs into guest rootfs /tmp (visible as /tmp inside proot)
"${ADB[@]}" push "$HELLO_EXE" "$RFS/tmp/hello.exe" >/dev/null
for deb in "${DEBS[@]}"; do
  "${ADB[@]}" push "$deb" "$RFS/tmp/$(basename "$deb")" >/dev/null
done
"${ADB[@]}" shell "mkdir -p $RFS/tmp" >/dev/null

# 3. Guest: install hangover debs (skip if wine --version already ok)
WINE_OK=0
guest 'wine --version >/dev/null 2>&1' && WINE_OK=1 || true
if [ "$WINE_OK" -eq 0 ]; then
  guest 'export DEBIAN_FRONTEND=noninteractive; cd /tmp && apt-get update -q && apt-get install -y ./hangover*.deb'
fi

# 4. Guest: create wineprefix dir then wineboot (timeout 600)
echo "=== wineboot ==="
guest 'mkdir -p /root/.wine-lodos && timeout 600 env WINEPREFIX=/root/.wine-lodos WINEDEBUG=-all HODLL64=libarm64ecfex.dll wine wineboot -i'

# 5. Guest: wine version + hello.exe
echo "=== wine version ==="
WINE_VER=$(guest 'WINEDEBUG=-all HODLL64=libarm64ecfex.dll wine --version')
echo "WINE_VERSION=$WINE_VER"

echo "=== hello.exe ==="
HELLO_OUT=$(guest 'timeout 300 env WINEPREFIX=/root/.wine-lodos WINEDEBUG=-all HODLL64=libarm64ecfex.dll wine /tmp/hello.exe')
echo "$HELLO_OUT"

# 6. Save full log
mkdir -p build/tablet-hangover
{
  echo "WINE_VERSION=$WINE_VER"
  echo "$HELLO_OUT"
} > build/tablet-hangover/smoke.log

echo "PASS"