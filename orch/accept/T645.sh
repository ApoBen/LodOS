#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
grep -q '^FIX: .\{10,\}' orch/tasks/T645.md || { echo "no FIX"; exit 1; }
f=android/winlator/src/main/java/app/gamenative/service/SteamService.kt
grep -q 'QR session kept across reconnect' $f || { echo "no reuse log line"; exit 1; }
(cd android && ./gradlew -q :app:assembleDebug >/dev/null 2>&1) || { echo "build fail"; exit 1; }
adb install -r android/app/build/outputs/apk/debug/app-debug.apk >/dev/null 2>&1 || { echo "install fail"; exit 1; }
adb shell am force-stop org.lodos.app; adb logcat -c
adb shell am start -n org.lodos.app/.steam.SteamLoginActivity >/dev/null 2>&1; sleep 150
log=$(adb logcat -d -v brief 2>/dev/null | grep -i 'SteamService\|QR' || true)
echo "$log" | grep -q 'Connected to Steam' || { echo "never connected"; exit 1; }
b=$(echo "$log" | grep -ci 'beginAuthSessionViaQR\|PollingInterval' || true)
k=$(echo "$log" | grep -c 'QR session kept across reconnect' || true)
echo "begin=$b kept=$k"
[ "$k" -ge 1 ] || { echo "no reconnect reuse observed in 150s"; exit 1; }
echo "$log" | grep -q 'QrAuthEnded' && { echo "QR auth ended"; exit 1; }
[ "$b" -le 1 ] || { echo "auth session re-begun $b times"; exit 1; }
echo PASS
