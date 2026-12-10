#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
(cd android && ./gradlew -q :app:assembleDebug >/dev/null 2>&1) || { echo "build fail"; exit 1; }
grep -rq 'DebugCommandReceiver' android/app/src/main/AndroidManifest.xml && { echo "receiver must be debug-only"; exit 1; }
grep -q 'android.permission.DUMP' android/app/src/debug/AndroidManifest.xml || { echo "no DUMP permission guard"; exit 1; }
adb install -r android/app/build/outputs/apk/debug/app-debug.apk >/dev/null 2>&1 || { echo "install fail"; exit 1; }
adb shell monkey -p org.lodos.app -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1; sleep 5   # fresh install = stopped state, broadcasts not delivered
out=$(adb shell am broadcast -a org.lodos.app.DEBUG -p org.lodos.app --es cmd state 2>&1 | tr -d '\r')
echo "$out" | grep -q '"steam_logged_in"' || { echo "state reply missing: $out"; exit 1; }
out=$(adb shell am broadcast -a org.lodos.app.DEBUG -p org.lodos.app --es cmd open --es screen steam-login 2>&1 | tr -d '\r'); sleep 3
adb shell dumpsys activity activities | grep -m1 topResumedActivity | grep -q SteamLoginActivity || { echo "open steam-login failed: $out"; exit 1; }
[ -s docs/debug-adb.md ] || { echo "no doc"; exit 1; }
echo PASS
