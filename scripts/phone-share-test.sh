#!/usr/bin/env bash
# T500 acceptance: Android storage dirs visible in the Linux guest + text clipboard both ways.
# Usage: scripts/phone-share-test.sh   Needs: phone (ANDROID_SERIAL), MANAGE_EXTERNAL_STORAGE-capable debug build.
# Prints KEY=1 per passing check (ANDROID_DIRS_VISIBLE, CLIP_ANDROID_TO_LINUX, CLIP_LINUX_TO_ANDROID); exit 1 otherwise.
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
set -u; export LC_ALL=C
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT" || exit 1
source orch/env.sh
PKG=org.lodos.app
APK="$ROOT/android/app/build/outputs/apk/debug/app-debug.apk"
ADB=(adb); [ -n "${ANDROID_SERIAL:-}" ] && ADB+=(-s "$ANDROID_SERIAL")
RUN() { "${ADB[@]}" shell "run-as $PKG sh -c '$1'" | tr -d '\r'; }
FAIL=0

(cd android && ./gradlew -q :app:assembleDebug) || { echo "BUILD_FAILED"; exit 1; }
"${ADB[@]}" install -r "$APK" >/dev/null || { echo "INSTALL_FAILED"; exit 1; }
bash scripts/phone-app-rootfs.sh >/dev/null 2>&1 || { echo "ROOTFS_FAILED"; exit 1; }
"${ADB[@]}" shell appops set $PKG MANAGE_EXTERNAL_STORAGE allow >/dev/null 2>&1 || true

# Fresh session from the launcher; wait for phosh (same readiness check as phone-files.sh)
"${ADB[@]}" shell am force-stop $PKG
"${ADB[@]}" shell monkey -p $PKG -c android.intent.category.LAUNCHER 1 >/dev/null
for _ in $(seq 1 60); do
  "${ADB[@]}" shell 'ps -A -o NAME' | tr -d '\r' | grep -qE '(^|/)phosh([[:space:]]|$)' && break
  sleep 3
done
sleep 10

# 1) Turkish Android dirs are symlinks into /sdcard and the targets exist on the phone
DIRS=$(RUN 'cd files/rootfs/home/lodos/Android 2>/dev/null && for d in İndirilenler Resimler Belgeler Müzik Videolar; do [ -L "$d" ] && [ -d "$d" ] && echo ok; done' | grep -c '^ok$')
if [ "$DIRS" = 5 ]; then echo "ANDROID_DIRS_VISIBLE=1"; else echo "ANDROID_DIRS_VISIBLE=0 (ok=$DIRS/5)"; FAIL=1; fi

# 2) Android -> Linux: set Android clip, the guest must read it with wl-paste
TOK_A="t500-a2l-$RANDOM$RANDOM"
bash "$(git rev-parse --show-toplevel)/scripts/logcat-rotate.sh" "${ADB[@]}"
"${ADB[@]}" shell am start -W -n "$PKG/.ProbeActivity" -e probe clip-set -e text "$TOK_A" >/dev/null
sleep 4
if bash scripts/phone-appexec.sh 'wl-paste -n' 2>/dev/null | grep -q "$TOK_A"; then
  echo "CLIP_ANDROID_TO_LINUX=1"
else
  echo "CLIP_ANDROID_TO_LINUX=0"; FAIL=1
fi

# 3) Linux -> Android: wl-copy in the guest, then the LodOS front activity must see it
TOK_L="t500-l2a-$RANDOM$RANDOM"
bash scripts/phone-appexec.sh "printf %s $TOK_L | wl-copy" >/dev/null 2>&1
sleep 8
bash "$(git rev-parse --show-toplevel)/scripts/logcat-rotate.sh" "${ADB[@]}"
"${ADB[@]}" shell am start -W -n "$PKG/.ProbeActivity" -e probe clip-get >/dev/null
sleep 5
if "${ADB[@]}" logcat -d -s LODOS_PROBE | tr -d '\r' | grep -q "CLIP_GET=$TOK_L"; then
  echo "CLIP_LINUX_TO_ANDROID=1"
else
  echo "CLIP_LINUX_TO_ANDROID=0"; FAIL=1
fi

[ "$FAIL" = 0 ] && echo PASS || { echo FAIL; exit 1; }
