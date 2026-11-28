#!/usr/bin/env bash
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

# Start the display host in the foreground, then invoke the same explicit
# service action used by SetupActivity's Start button. The service will start
# its own DisplayActivity with client=session as defined by DesktopLaunchPlan.
"${ADB[@]}" shell am force-stop "$PKG" || true
"${ADB[@]}" logcat -c
"${ADB[@]}" shell am start -W -n "$PKG/.DisplayActivity" --es client session >/dev/null
"${ADB[@]}" shell am start-foreground-service -n "$PKG/.session.GuestSessionService" \
  -a org.lodos.app.session.START --ez sdcard_granted false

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
"${ADB[@]}" exec-out screencap -p > "$OUT/T103.png"
cp "$OUT/T103.png" docs/screens/T103-app-phosh.png
echo "PHONE_APP_DESKTOP READY"
