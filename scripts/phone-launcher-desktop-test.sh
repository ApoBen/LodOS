#!/usr/bin/env bash
# T110: launch the installed app through its real launcher entry point and
# verify the app-uid phoc/phosh session reaches the hosted display.
set -euo pipefail
cd "$(dirname "$0")/.."
source orch/env.sh

ADB=(adb)
[[ -n "${ANDROID_SERIAL:-}" ]] && ADB+=( -s "$ANDROID_SERIAL" )
PKG=org.lodos.app
APK=android/app/build/outputs/apk/debug/app-debug.apk
OUT=build/phone-launcher-desktop
mkdir -p "$OUT" docs/screens

(cd android && ./gradlew --no-daemon --console=plain -q :app:assembleDebug)
"${ADB[@]}" install -r "$APK"
"${ADB[@]}" shell am force-stop "$PKG" || true
"${ADB[@]}" logcat -c
"${ADB[@]}" shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1

ready=0
for _ in $(seq 1 120); do
  ps=$("${ADB[@]}" shell 'ps -A -o USER,NAME' | tr -d '\r')
  if grep -Eq '^u0_a[0-9]+ +phoc([[:space:]]|$)' <<<"$ps" &&
     grep -Eq '^u0_a[0-9]+ +phosh([[:space:]]|$)' <<<"$ps"; then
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
  echo "timed out waiting for phoc and phosh" >&2
  exit 1
}

sleep 2
"${ADB[@]}" exec-out screencap -p > "$OUT/launcher-phosh.png"
cp "$OUT/launcher-phosh.png" docs/screens/T110-launcher-phosh.png
echo "PHONE_LAUNCHER_DESKTOP READY"
