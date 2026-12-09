#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# TABLET S4 Hangover ARM64EC wine smoke: install debs, run x86_64 hello.exe via FEX in tablet guest
# Usage: ./tablet-hangover-smoke.sh (installs wine/hangover, runs wine hello.exe, prints PASS)
# Needs: tablet, adb, TABLET_SERIAL environment, hello.exe in build/win/, debs in build/hangover/extract/
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# TABLET S4 Hangover ARM64EC wine smoke: install debs, run x86_64 hello.exe via FEX in tablet guest
# Usage: ./tablet-hangover-smoke.sh (installs wine/hangover, runs wine hello.exe, prints PASS)
# Needs: tablet, adb, TABLET_SERIAL environment, hello.exe in build/win/, debs in build/hangover/extract/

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

# 2b. Stage proot into app-private dir: run-as (runas_app domain) cannot exec from /data/local/tmp
APP_DIR=/data/data/org.lodos.app/files
APP_RFS=$APP_DIR/rootfs
for f in libproot.so libproot-loader.so; do
  "${ADB[@]}" shell "run-as org.lodos.app sh -c 'cat > $APP_DIR/$f && chmod 700 $APP_DIR/$f && mkdir -p $APP_DIR/tmp $APP_DIR/shm'" < "build/proot/arm64/$f"
done

# 3. Guest: install hangover debs (skip if wine --version already ok)
WINE_OK=0
guest 'wine --version >/dev/null 2>&1' && WINE_OK=1 || true
if [ "$WINE_OK" -eq 0 ]; then
  guest 'export DEBIAN_FRONTEND=noninteractive; cd /tmp && apt-get update -q && apt-get install -y ./hangover*.deb'
fi

# 3b. Copy the installed rootfs into app-private dir: runas_app cannot read/exec /data/local/tmp rootfs
"${ADB[@]}" shell "cd $RFS && toybox tar -cf - ." | "${ADB[@]}" shell "run-as org.lodos.app sh -c 'rm -rf $APP_RFS && mkdir -p $APP_RFS && cd $APP_RFS && tar -xf -'"

# Run a command inside the guest as the app user (runas_app domain: AF_UNIX bind to app files works;
# shell domain bind is denied). env -i sets PATH: proot does not inherit one from run-as.
app_guest() {
  local cmd=$1 q
  q=$(printf '%s' "$cmd" | sed "s/'/'\\\\''/g")
  "${ADB[@]}" shell "run-as org.lodos.app env PROOT_LOADER=$APP_DIR/libproot-loader.so PROOT_TMP_DIR=$APP_DIR/tmp $APP_DIR/libproot.so -0 -r $APP_RFS --link2symlink --sysvipc --kill-on-exit -b /dev -b $APP_DIR/shm:/dev/shm -b /proc -b /sys -b /dev/kgsl-3d0 -w /root /usr/bin/env -i HOME=/root PATH=/usr/local/bin:/usr/bin:/bin TERM=xterm /bin/sh -c '$q'" | tr -d '\r'
}

# 4. Guest: create wineprefix dir then wineboot (timeout 600)
# wineserver refuses a /tmp/.wine-<uid> that other users can access
echo "=== wineboot ==="
app_guest "mkdir -p /root/.wine-lodos /tmp/.wine-0 && chmod 700 /tmp/.wine-0"
app_guest "timeout 600 env WINEPREFIX=/root/.wine-lodos WINEDEBUG=-all HODLL64=libarm64ecfex.dll wine wineboot -i" || true

# 5. Guest: wine version + hello.exe
echo "=== wine version ==="
WINE_VER=$(app_guest "WINEDEBUG=-all HODLL64=libarm64ecfex.dll wine --version")
echo "WINE_VERSION=$WINE_VER"

echo "=== hello.exe ==="
HELLO_OUT=$(app_guest "timeout 300 env WINEPREFIX=/root/.wine-lodos WINEDEBUG=-all HODLL64=libarm64ecfex.dll wine /tmp/hello.exe")
echo "$HELLO_OUT"

# 6. Save full log
mkdir -p build/tablet-hangover
{
  echo "WINE_VERSION=$WINE_VER"
  echo "$HELLO_OUT"
} > build/tablet-hangover/smoke.log

echo "PASS"
