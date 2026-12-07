#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
[[ $# -eq 1 ]] || { echo "usage: $0 '<shell command>'" >&2; exit 2; }
source orch/env.sh
ADB=(adb); [[ -n "${ANDROID_SERIAL:-}" ]] && ADB+=( -s "$ANDROID_SERIAL" )
PKG=org.lodos.app
LOG=files/run/appexec.log
quote() { local s=${1//\'/\'\\\'\'}; printf "'%s'" "$s"; }
(cd android && ./gradlew --no-daemon --console=plain -q -Pkotlin.compiler.execution.strategy=in-process :app:assembleDebug) >/dev/null
"${ADB[@]}" install -r android/app/build/outputs/apk/debug/app-debug.apk >/dev/null
"${ADB[@]}" shell run-as "$PKG" mkdir -p files/run
"${ADB[@]}" shell "am start -W -n '$PKG/.WineLauncherActivity' --es cmd $(quote "$1; echo APPEXEC_DONE")" >/dev/null
done=0
for _ in $(seq 1 60); do
  if "${ADB[@]}" shell run-as "$PKG" grep -q APPEXEC_DONE "$LOG" 2>/dev/null; then done=1; break; fi
  sleep 1
done
"${ADB[@]}" shell run-as "$PKG" cat "$LOG" 2>/dev/null || true
[[ $done == 1 ]] || { echo "APPEXEC_TIMEOUT" >&2; exit 1; }
