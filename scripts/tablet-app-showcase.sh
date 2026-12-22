#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# T281: also prints PHOC_INI_MODE (phoc output mode, follows orientation).
# T280: real app path on the tablet: current debug APK in the launcher -> phosh desktop on
# GPU (phoc gles2 -> Mesa zink -> glibc Turnip ICD, direct KGSL). Leaves the desktop visible,
# prints APP_GL_RENDERER=<string> and saves docs/screens/T280-tablet-app.png. TABLET_SERIAL only.
# Usage: TABLET_SERIAL=<tablet-serial> scripts/tablet-app-showcase.sh
# Needs: phone (tablet), pc (gradle build)
set -euo pipefail
cd "$(dirname "$0")/.."
source orch/env.sh
source orch/local/env 2>/dev/null || true
: "${TABLET_SERIAL:?TABLET_SERIAL missing (never the phone serial)}"
[ "$TABLET_SERIAL" != "${ANDROID_SERIAL:-}" ] || { echo "TABLET_SERIAL must not be the phone serial"; exit 1; }
ADB=(adb -s "$TABLET_SERIAL")
PKG=org.lodos.app
APK=android/app/build/outputs/apk/debug/app-debug.apk
PNG=docs/screens/T281-tablet-landscape.png
OUT=build/tablet-app-showcase
mkdir -p "$OUT" docs/screens

guest_sh() { "${ADB[@]}" shell "run-as $PKG sh -c '$*'" | tr -d '\r'; }

# The app's Turnip guest ICD name (GuestGpuEnv) may not match the tablet rootfs image (T144/T192
# ship lodos_freedreno_icd.json); point the expected name at the same manifest.
ensure_guest_turnip_icd() {
  guest_sh "if [ ! -f files/rootfs/usr/share/vulkan/icd.d/lodos_freedreno_glibc.json ] && [ -f files/rootfs/usr/share/vulkan/icd.d/lodos_freedreno_icd.json ]; then cp files/rootfs/usr/share/vulkan/icd.d/lodos_freedreno_icd.json files/rootfs/usr/share/vulkan/icd.d/lodos_freedreno_glibc.json; echo ICD_ALIASED; else echo ICD_OK; fi"
}

# Debug keystore must stay writable for AGP; ~/.android may be read-only in the sandbox.
# Reusing the same key keeps the installed app data (guest rootfs) across `install -r`.
prepare_signing_key() {
  export ANDROID_USER_HOME="$PWD/build/android-user-home"
  mkdir -p "$ANDROID_USER_HOME"
  if [ -f "$HOME/.android/debug.keystore" ]; then
    cp -f "$HOME/.android/debug.keystore" "$ANDROID_USER_HOME/debug.keystore"
    chmod 600 "$ANDROID_USER_HOME/debug.keystore"
  fi
}

install_apk() {
  before=$("${ADB[@]}" shell dumpsys package $PKG 2>/dev/null | sed -n 's/.*lastUpdateTime=\([^ ]*\).*/\1/p' | head -1)
  if out=$("${ADB[@]}" install -r "$APK" 2>&1); then
    echo "$out" | tail -1
    return 0
  fi
  echo "$out" | tail -2
  echo "NEEDS_USER=install-confirm"
  for _ in $(seq 1 120); do
    now=$("${ADB[@]}" shell dumpsys package $PKG 2>/dev/null | sed -n 's/.*lastUpdateTime=\([^ ]*\).*/\1/p' | head -1)
    if [ -n "$now" ] && [ "$now" != "$before" ]; then
      echo "install confirmed"
      return 0
    fi
    sleep 1
  done
  echo "install not confirmed within 120s" >&2
  return 1
}

# Desktop runtime (lodos-init + phoc/phosh units) is installed by the debug desktop-packages
# probe on first use; reuse it instead of a second launch path.
ensure_app_runtime() {
  if guest_sh "[ -x files/rootfs/usr/sbin/lodos-init ] && [ -f files/rootfs/etc/systemd/system/lodos-phoc.service ] && echo yes" | grep -q yes; then
    return 0
  fi
  echo "provisioning app desktop runtime (ProbeActivity desktop-packages)"
  "${ADB[@]}" shell am force-stop $PKG
  bash "$(git rev-parse --show-toplevel)/scripts/logcat-rotate.sh" "${ADB[@]}"
  "${ADB[@]}" shell am start -W -n "$PKG/.ProbeActivity" -e probe desktop-packages >/dev/null
  for _ in $(seq 1 900); do
    if "${ADB[@]}" logcat -d -s LODOS_PROBE | grep -q 'DESKTOP_PACKAGES_DONE'; then
      return 0
    fi
    if "${ADB[@]}" logcat -d -s LODOS_PROBE | grep -q 'DESKTOP_PACKAGES_FAILED'; then
      "${ADB[@]}" logcat -d -s LODOS_PROBE | tail -10
      return 1
    fi
    sleep 2
  done
  echo "desktop package provisioning timed out" >&2
  return 1
}

cleanup() {
  # Task ends with the desktop visible and the screen NOT dimmed: drop the keeper work marker
  # (keeper restores brightness on its own), wake the screen, keep the app in the foreground.
  "${ADB[@]}" shell 'rm -f /data/local/tmp/lodos/work; input keyevent KEYCODE_WAKEUP' >/dev/null 2>&1 || true
  sleep 3
}
trap cleanup EXIT

SIZE=$("${ADB[@]}" shell wm size | tr -d '\r' | sed -n 's/^Physical size: //p' | head -1)
echo "TABLET_SIZE=$SIZE"

prepare_signing_key
(cd android && ./gradlew --no-daemon --console=plain -q :app:assembleDebug </dev/null)
[ -s "$APK" ] || { echo "missing $APK"; exit 1; }
install_apk

guest_sh "[ -f files/rootfs/etc/debian_version ] && echo yes" | grep -q yes || {
  echo "app rootfs missing in files/rootfs (run the rootfs probe first)" >&2
  exit 1
}
ensure_guest_turnip_icd
ensure_app_runtime

"${ADB[@]}" shell input keyevent KEYCODE_WAKEUP >/dev/null 2>&1 || true
"${ADB[@]}" shell am force-stop $PKG
bash "$(git rev-parse --show-toplevel)/scripts/logcat-rotate.sh" "${ADB[@]}"
# T281: drop the previous run's init.log, else the ready check can match a stale session
guest_sh "mv -f files/rootfs/tmp/lodos-desk/init.log files/rootfs/tmp/lodos-desk/init.log.1 2>/dev/null || true" >/dev/null
"${ADB[@]}" shell monkey -p $PKG -c android.intent.category.LAUNCHER 1 >/dev/null

ready=0; R=
for _ in $(seq 1 1200); do
  LOG=$(guest_sh "cat files/rootfs/tmp/lodos-desk/init.log 2>/dev/null" || true)
  R=$(sed -n 's/.*GL renderer: //p' <<< "$LOG" | tail -1)
  if [ -n "$R" ] && grep -q 'Phosh ready after' <<< "$LOG"; then
    ready=1; break
  fi
  if "${ADB[@]}" logcat -d -s LodOS.Session | grep -q 'state=Failed'; then
    "${ADB[@]}" logcat -d -s LodOS.Session | tail -10
    echo "guest session failed" >&2
    exit 1
  fi
  sleep .5
done
[ "$ready" = 1 ] || { echo "desktop did not start (init log tail):"; tail -20 <<< "${LOG:-}"; exit 1; }

echo "APP_GL_RENDERER=$R"
case "$R" in
  *llvmpipe*|*softpipe*|*swrast*|*lavapipe*|*Lavapipe*) echo "software renderer: $R" >&2; exit 1 ;;
esac
case "$R" in
  *zink*|*Zink*|*Turnip*|*Adreno*) ;;
  *) echo "renderer is not Turnip/Adreno: $R" >&2; exit 1 ;;
esac

# T281: phoc output mode as actually written (must match the current orientation)
echo "PHOC_INI_MODE=$(guest_sh 'grep -h ^mode= files/rootfs/tmp/lodos-desk-*.ini | head -1 | cut -d= -f2')"

sleep 3
ANDROID_SERIAL="$TABLET_SERIAL" scripts/lodos-screencap.sh "$OUT/T281-tablet-landscape.png"
[ -s "$OUT/T281-tablet-landscape.png" ] || { echo "empty screencap" >&2; exit 1; }
cp "$OUT/T281-tablet-landscape.png" "$PNG"
echo "APP_DESKTOP_READY=1 PNG=$PNG"
