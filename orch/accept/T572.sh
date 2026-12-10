#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
grep -q '^ROOT_CAUSE: .\{10,\}' orch/tasks/T572.md || { echo "no ROOT_CAUSE"; exit 1; }
grep -q '^FIX: .\{10,\}' orch/tasks/T572.md || { echo "no FIX"; exit 1; }
adb shell svc wifi enable >/dev/null 2>&1 || true; adb shell svc data enable >/dev/null 2>&1 || true
(cd android && ./gradlew -q :app:assembleDebug >/dev/null 2>&1) || { echo "build fail"; exit 1; }
# runtime check (coord 12-10): Steam CM connection must stay up on the login screen (no code-initiated disconnect loop)
adb install -r android/app/build/outputs/apk/debug/app-debug.apk >/dev/null 2>&1 || { echo "install fail"; exit 1; }
adb shell am force-stop org.lodos.app; adb logcat -c
adb shell am start -n org.lodos.app/.steam.SteamLoginActivity >/dev/null 2>&1; sleep 75
log=$(adb logcat -d -v brief 2>/dev/null | grep 'SteamService' || true)
echo "$log" | grep -q 'Connected to Steam' || { echo "never connected"; exit 1; }
n=$(echo "$log" | grep -c 'Disconnect called: true' || true)
[ "$n" -eq 0 ] || { echo "disconnect loop still present ($n code-initiated disconnects in 75s)"; exit 1; }
echo "$log" | grep -q 'CancellationException' && { echo "QR auth poll still cancelled"; exit 1; }
echo PASS
