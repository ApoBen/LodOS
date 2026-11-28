#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"
source orch/env.sh
APK=android/app/build/outputs/apk/debug/app-debug.apk
[[ -s "$APK" ]] || { echo "debug APK missing: $APK" >&2; exit 1; }
adb install -r "$APK" >/dev/null
if ! adb shell run-as org.lodos.app test -f files/rootfs/etc/debian_version >/dev/null 2>&1; then
  bash scripts/phone-app-rootfs.sh
fi
adb shell am force-stop org.lodos.app
adb shell am start -W -n org.lodos.app/.terminal.TerminalActivity >/dev/null
sleep 2
adb shell input text 'cat%s/etc/debian_version'
adb shell input keyevent 66
sleep 2
mkdir -p docs/screens
adb shell screencap -p /data/local/tmp/lodos/T057-terminal.png
adb pull /data/local/tmp/lodos/T057-terminal.png docs/screens/T057-terminal.png >/dev/null
adb shell am force-stop org.lodos.app
