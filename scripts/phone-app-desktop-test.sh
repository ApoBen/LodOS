#!/usr/bin/env bash
# Start normal GuestSessionService desktop flow as app uid and capture phosh desktop.
# Usage: phone-app-desktop-test.sh [no args]
# Needs: phone
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# T103: start the normal GuestSessionService desktop flow as the app uid and
# capture the resulting phosh desktop while leaving the session alive.
set -euo pipefail
cd "$(dirname "$0")/.."
source orch/env.sh

ADB=(adb)
[[ -n "${ANDROID_SERIAL:-}" ]] && ADB+=( -s "$ANDROID_SERIAL" )
PKG=org.lodos.app
APK=android/app/build/outputs/apk/debug/app-debug.apk
OUT=build/phone-app-desktop
mkdir -p "$OUT" docs/screens

(cd android && ./gradlew --no-daemon --console=plain -q :app:assembleDebug)
"${ADB[@]}" install -r "$APK"

# This helper is idempotent when the private rootfs is already present.
bash scripts/phone-app-rootfs.sh

# The base Debian rootfs does not include a desktop. Install the packages used
# by the existing T043 phosh session, from the app uid through proot.
bash "$(git rev-parse --show-toplevel)/scripts/logcat-rotate.sh" "${ADB[@]}"
"${ADB[@]}" shell am start -W -n "$PKG/.ProbeActivity" -e probe desktop-packages >/dev/null
packages_ready=0
for _ in $(seq 1 900); do
  if "${ADB[@]}" logcat -d -s LODOS_PROBE | grep -q 'DESKTOP_PACKAGES_DONE'; then
    packages_ready=1
    break
  fi
  if "${ADB[@]}" logcat -d -s LODOS_PROBE | grep -q 'DESKTOP_PACKAGES_FAILED'; then
    "${ADB[@]}" logcat -d -s LODOS_PROBE
    exit 1
  fi
  sleep 1
done
[[ "$packages_ready" = 1 ]] || { echo "timed out installing desktop packages" >&2; exit 1; }

# Invoke the same explicit service action used by the Start button. Android's
# background-activity launch policy blocks the service's host launch from adb,
# so this debug-only harness extra lets adb foreground the matching activity.
"${ADB[@]}" shell am force-stop "$PKG" || true
bash "$(git rev-parse --show-toplevel)/scripts/logcat-rotate.sh" "${ADB[@]}"
"${ADB[@]}" shell am start-foreground-service -n "$PKG/.session.GuestSessionService" \
  -a org.lodos.app.session.START --ez sdcard_granted false --ez debug_external_display true
# Let the service finish EnsureRunDir (including stale socket cleanup) first.
sleep 1
"${ADB[@]}" shell am start -W -n "$PKG/.DisplayActivity" --es client session >/dev/null

ready=0
for _ in $(seq 1 90); do
  if "${ADB[@]}" shell 'ps -A -o NAME' | tr -d '\r' | grep -qE '(^|/)phosh([[:space:]]|$)'; then
    ready=1
    break
  fi
  if "${ADB[@]}" logcat -d -s LodOS.Session | grep -q 'state=Failed'; then
    "${ADB[@]}" logcat -d -s LodOS.Session
    exit 1
  fi
  sleep 1
done
[[ "$ready" = 1 ]] || {
  "${ADB[@]}" logcat -d -s LodOS.Session
  echo "timed out waiting for phosh" >&2
  exit 1
}

sleep 2
scripts/lodos-screencap.sh "$OUT/T103.png"
cp "$OUT/T103.png" docs/screens/T103-app-phosh.png
echo "PHONE_APP_DESKTOP READY"
