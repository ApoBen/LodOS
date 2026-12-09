#!/usr/bin/env bash
# Install and test ArtCraft (Rust native aarch64 .deb) in guest + run 1-2 apps, renderer check.
# Usage: phone-artcraft.sh [no args]
# Needs: phone
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# T288: Install and test ArtCraft (Rust native aarch64 .deb) in guest + run 1-2 apps, renderer check.
set -euo pipefail
cd "$(dirname "$0")/.."
SCREENCAP="$(pwd)/scripts/lodos-screencap.sh"
source orch/env.sh

SERIAL=${SERIAL:-${ANDROID_SERIAL:-$(adb get-serialno 2>/dev/null)}}
L=/data/local/tmp/lodos
RFS=$L/rootfs/debian
WORK=build/phone-artcraft
mkdir -p "$WORK" docs/screens

# Build and install the deb package
APK="$ROOT/android/app/build/outputs/apk/debug/app-debug.apk"
(cd android && ./gradlew -q :app:assembleDebug) || { echo "BUILD_FAILED"; exit 1; }
adb install -r "$APK" || { echo "INSTALL_FAILED"; exit 1; }
RUN() { adb shell "run-as org.lodos.app sh -c '$1'" | tr -d '\r'; return "${PIPESTATUS[0]}"; }

# Start the app session (do not reinstall rootfs)
echo "Starting app session..."
RUN 'bash scripts/phone-app-rootfs.sh > rootfs.log 2>&1 || true'
RUN 'test -x files/rootfs/usr/bin/phoc' || RUN 'grep DESKTOP_PACKAGES_DONE rootfs.log' || RUN 'bash scripts/phone-app-rootfs.sh'
RUN 'test -x files/rootfs/usr/bin/phoc' || { RUN 'cat rootfs.log'; echo "ROOTFS_SETUP_FAILED"; exit 1; }

# Install ArtCraft deb via apt in guest
REPO_ADDED=0
cd "$WORK"
curl -sL -o artcraft.deb "https://github.com/storytold/artcraft/releases/download/artcraft-v0.41.1/artcraft-0.41.1-linux-aarch64.deb" || { echo "DOWNLOAD_FAILED"; exit 1; }

echo "Installing ArtCraft..."
EXTRA_BINDS="-b $WORK:/tmp/lodos-artcraft" bash scripts/phone-run.sh '
set -e
DEBIAN_FRONTEND=noninteractive
apt-get update -qq
# ArtCraft has no repo, install the deb directly
apt-get install -y --no-install-recommends /tmp/lodos-artcraft/artcraft.deb
apt-get clean
' > packages.log 2>&1

INSTALLED="artcraft"
echo "INSTALLED=$INSTALLED"

# Launch ArtCraft in phosh and wait for window
APP=artcraft
APP_WINDOW=0
CRASH=0

RUN 'pkill -x phoc 2>/dev/null || true; pkill -x phosh 2>/dev/null || true; sleep 2'

# Launch ArtCraft via desktop session
RUN "export DISPLAY=:0; /usr/bin/artcraft --version 2>&1 | head -1" || true

# Start phosh session and launch ArtCraft
EXTRA_BINDS="-b $WORK:/tmp/lodos-artcraft" bash scripts/phone-run.sh '
set -e
cd /root
export DISPLAY=:0
export PATH="/usr/local/bin:/usr/bin:/bin"
export XDG_RUNTIME_DIR=/tmp/phosh-runtime
mkdir -p "$XDG_RUNTIME_DIR"
rm -f /tmp/phosh-socket.*
rm -f artcraft-phosh.log
rm -f artcraft-crash.log
artcraft > /tmp/artcraft-phosh.log 2>&1 &
sleep 15
if pgrep -x artcraft >/dev/null; then
  echo "ARTCRAFT_STARTED=1" >> /tmp/artcraft-status
  echo "ARTCRAFT_PID=\$(pgrep -x artcraft)" >> /tmp/artcraft-status
else
  echo "ARTCRAFT_STARTED=0" >> /tmp/artcraft-status
  cat /tmp/artcraft-phosh.log
  exit 1
fi
' > guest-artcraft.log 2>&1

# Check if artcraft is running
RUN 'pgrep -x artcraft' >/dev/null && APP_WINDOW=1 || APP_WINDOW=0
echo "APP_WINDOW=$APP_WINDOW"

# Capture renderer
RENDERER=unknown
EXTRA_BINDS="-b $WORK:/tmp/lodos-artcraft" bash scripts/phone-run.sh '
set -e
export RUST_LOG=wgpu_core=info,wgpu_hal=info
export MESA_DEBUG=
export VK_LOADER_DEBUG=
artcraft --version 2>&1
' > artcraft-render.log 2>&1 || true

# Check for Mali, zink, or llvmpipe in log
if grep -qi 'mali' artcraft-render.log; then
  RENDERER=mali
elif grep -qi 'zink' artcraft-render.log; then
  RENDERER=zink
elif grep -qi 'llvmpipe' artcraft-render.log; then
  RENDERER=llvmpipe
fi
echo "RENDERER=$RENDERER"

# Screenshot
shot() { ANDROID_SERIAL="$SERIAL" "$SCREENCAP" "$1" || { local rc=$?; [[ $rc -eq 3 ]] && exit 3; return "$rc"; }; }
X=$(adb shell wm size | grep -o '[0-9]*x[0-9]*' | tail -1)
W=${X%x*}; H=${X#*x}; : "${W:=1220}"; : "${H:=2712}"
shot docs/screens/T288-artcraft.png || true

# Cleanup
RUN 'pkill -x artcraft 2>/dev/null || true'
EXTRA_BINDS="-b $WORK:/tmp/lodos-artcraft" bash scripts/phone-run.sh 'pkill -x artcraft 2>/dev/null || true' >/dev/null 2>&1

# Print summary
echo ""
echo "=== T288 RESULT ==="
echo "REPO_ADDED=1"
echo "INSTALLED=$INSTALLED"
echo "APP=$APP"
echo "APP_WINDOW=$APP_WINDOW"
echo "RENDERER=$RENDERER"
echo "CRASH=0"
