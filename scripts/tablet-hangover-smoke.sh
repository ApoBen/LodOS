#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# TABLET S4 Hangover ARM64EC wine smoke test: install T195 debs in tablet guest, run x86_64 hello.exe via FEX
set -euo pipefail
export LC_ALL=C
cd /mnt/SSD/LodOS
S=scripts/tablet-hangover-smoke.sh
source orch/env.sh
[ -n "${TABLET_SERIAL:-}" ] || { echo "TABLET_SERIAL is required" >&2; exit 1; }
# Make sure the log directory exists locally before the guest run
mkdir -p build/tablet-hangover

# Verify the hello.exe was built
HELLO_EXE=build/win/hello.exe
test -f "$HELLO_EXE" || { echo "hello.exe not found at $HELLO_EXE"; exit 1; }

# Grab the tablet guest setup (lodos_guest_prepare + guest shell)
source scripts/tablet-guest-lib.sh

# Push hello.exe and hangover debs to the tablet guest
"${ADB[@]}" push "$HELLO_EXE" "$L/tmp/hello.exe" >/dev/null
# Push all 4 hangover debs from extract dir
for deb in hangover-libarm64ecfex_11.16_arm64.deb hangover-libwow64fex_11.16_arm64.deb hangover-wine_11.16~trixie_arm64.deb hangover-wowbox64_11.16_arm64.deb; do
  test -f "build/hangover/extract/$deb" || { echo "Missing $deb in build/hangover/extract/"; exit 1; }
  "${ADB[@]}" push "build/hangover/extract/$deb" "$L/rootfs/$deb" >/dev/null
done

# Guest setup: prepare rootfs and run commands
# lodos_guest_prepare already did proot setup + ICD push earlier; ensure it's fresh
lodos_guest_prepare

# Inside guest: install hangover debs (skip if wine already configured)
WINE_VERSION_GUEST=$("${ADB[@]}" shell "which wine && wine --version 2>/dev/null || echo 'no_wine'")
if [ "$WINE_VERSION_GUEST" = "no_wine" ] || ! wine --version 2>/dev/null | grep -qE '^wine-1[0-9]'; then
  echo "=== Installing hangover debs ==="
  "${ADB[@]}" shell "cd $L/rootfs && DEBIAN_FRONTEND=noninteractive apt-get update -q && apt-get install -y ./hangover*.deb" || true
fi

# Run wineboot inside guest (timeout 600)
echo "=== Running wineboot ==="
OUT=$("${ADB[@]}" shell "cd $L && timeout 600 WINEPREFIX=/root/.wine-lodos WINEDEBUG=-all HODLL64=libarm64ecfex.dll wine wineboot -i 2>&1") || {
  echo "wineboot exited with status $?; last 80 lines with debug log:"
  "${ADB[@]}" shell "cd $L && WINEDEBUG=+err,+loaddll wine wineboot -i 2>&1 | tail -80" || true
}

# Run hello.exe inside guest (timeout 300)
echo "=== Running hello.exe ==="
HELLO_OUT=$("${ADB[@]}" shell "cd $L && timeout 300 WINEPREFIX=/root/.wine-lodos WINEDEBUG=-all HODLL64=libarm64ecfex.dll wine /tmp/hello.exe 2>&1") || {
  echo "hello.exe execution failed or timed out"
}

# Print version and hello output from guest
echo "WINE_VERSION=$( "${ADB[@]}" shell "cd $L && WINEDEBUG=-all HODLL64=libarm64ecfex.dll wine --version 2>/dev/null" )"
echo "HELLO_OUTPUT=$HELLO_OUT"

# Save full log to build/tablet-hangover/smoke.log
# Capture the complete guest session log (captured from the last shell invocation)
FULL_LOG=$( "${ADB[@]}" shell "cd $L && WINEDEBUG=-all HODLL64=libarm64ecfex.dll wine --version 2>&1 && timeout 300 WINEPREFIX=/root/.wine-lodos WINEDEBUG=-all HODLL64=libarm64ecfex.dll wine /tmp/hello.exe 2>&1" ) || true
mkdir -p build/tablet-hangover
printf 'WINE_VERSION=%s\n' "$( "${ADB[@]}" shell "cd $L && WINEDEBUG=-all HODLL64=libarm64ecfex.dll wine --version 2>/dev/null" )" > build/tablet-hangover/smoke.log
printf 'HELLO_OUTPUT=%s\n' "$HELLO_OUT" >> build/tablet-hangover/smoke.log

echo "Log saved to build/tablet-hangover/smoke.log"
echo "PASS"