#!/usr/bin/env bash
# T087: exercise the installed app's managed guest audio path on a connected phone.
set -euo pipefail
cd "$(dirname "$0")/.."
source orch/env.sh
SERIAL=${SERIAL:-${ANDROID_SERIAL:-$(adb get-serialno 2>/dev/null)}}
A=(adb -s "$SERIAL")
PKG=org.lodos.app
RFS=/data/local/tmp/lodos/rootfs/debian
OUT=/tmp/T087.dumpsys
mkdir -p build/T087
cleanup() {
  set +e
  "${A[@]}" shell am force-stop "$PKG" >/dev/null 2>&1
}
trap cleanup EXIT INT TERM

bash scripts/phone-rootfs.sh
PKGS="dbus pulseaudio pulseaudio-utils sox" bash scripts/guest-setup.sh
android/gradlew -p android -Pkotlin.compiler.execution.strategy=in-process :app:assembleDebug
"${A[@]}" install -r android/app/build/outputs/apk/debug/app-debug.apk

# The debug-only launcher intent starts the service, AAudio bridge, and test guest.
"${A[@]}" shell am force-stop "$PKG"
"${A[@]}" push scripts/guest/audio-start.sh "$RFS/tmp/T087-audio-start.sh" >/dev/null
"${A[@]}" push scripts/guest/pulse-lodos.pa "$RFS/usr/share/lodos/pulse-lodos.pa" >/dev/null
"${A[@]}" push scripts/guest/audio-test.sh "$RFS/tmp/T087-audio-test.sh" >/dev/null
"${A[@]}" shell "chmod 755 $RFS/tmp/T087-audio-start.sh $RFS/tmp/T087-audio-test.sh"
"${A[@]}" shell am start -n "$PKG/.MainActivity" --ez debug_start_guest_session true
APP_UID=$("${A[@]}" shell dumpsys package "$PKG" | sed -n 's/.*appId=\([0-9]*\).*/\1/p' | head -1 | tr -d '\r')
TRACK_FOUND=0
for _ in $(seq 1 30); do
  "${A[@]}" shell dumpsys audio >"$OUT"
  if grep -Eiq "u/pid:${APP_UID}/.*state:started" "$OUT"; then TRACK_FOUND=1; break; fi
  sleep .1
done
"${A[@]}" shell dumpsys media.audio_flinger >>"$OUT"
if [ "$TRACK_FOUND" -ne 1 ]; then
  echo "No active playback track for $PKG uid=$APP_UID" >&2
  "${A[@]}" logcat -d -s LodOS.Session | tail -40 >&2
  "${A[@]}" shell "cat /data/user/0/$PKG/files/logs/T087-audio-guest.log 2>/dev/null" >&2 || true
  exit 1
fi
echo "AUDIO_TRACK_ACTIVE uid=$APP_UID"
echo "package=$PKG uid=$APP_UID active AAudio track observed" >>"$OUT"
"${A[@]}" logcat -d -s LodOS.Session | grep -E 'audio test guest exited|audio daemon:' | tee build/T087/audio.log || true
"${A[@]}" shell am force-stop "$PKG"
if "${A[@]}" shell ps -A | grep -E '[l]odos-audio|[p]root'; then
  echo 'leftover guest audio process' >&2
  exit 1
fi
echo 'PHONE_AUDIO PASS'
