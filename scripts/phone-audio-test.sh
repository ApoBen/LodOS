#!/usr/bin/env bash
# T087: exercise the installed app's managed guest audio path on a connected phone.
set -euo pipefail
cd "$(dirname "$0")/.."
source orch/env.sh
SERIAL=${SERIAL:-${ANDROID_SERIAL:-$(adb get-serialno 2>/dev/null)}}
A=(adb -s "$SERIAL")
PKG=org.lodos.app
RUN=/data/local/tmp/lodos/run
RFS=/data/local/tmp/lodos/rootfs/debian
OUT=/tmp/T087.dumpsys
mkdir -p build/T087
cleanup() {
  set +e
  "${A[@]}" shell am force-stop "$PKG" >/dev/null 2>&1
  "${A[@]}" shell am start -n "$PKG/.MainActivity" --ez debug_reset_audio_test true >/dev/null 2>&1
  sleep .5
  "${A[@]}" shell am force-stop "$PKG" >/dev/null 2>&1
  "${A[@]}" shell "pkill -f lodos-audio 2>/dev/null || true; pkill -f proot 2>/dev/null || true" >/dev/null 2>&1
}
trap cleanup EXIT INT TERM

bash scripts/phone-rootfs.sh
PKGS="dbus pulseaudio pulseaudio-utils sox" bash scripts/guest-setup.sh
android/gradlew -p android -Pkotlin.compiler.execution.strategy=in-process :app:assembleDebug
"${A[@]}" install -r android/app/build/outputs/apk/debug/app-debug.apk

# The test-only launcher intent starts DisplayActivity, then starts the session.
"${A[@]}" shell am force-stop "$PKG"
"${A[@]}" shell am start -n "$PKG/.MainActivity" --ez debug_start_guest_session true

# Wait for the managed guest's PulseAudio endpoint, then play a 3s 440 Hz tone
# in the guest rootfs while the APK-owned AAudio daemon is active.
"${A[@]}" push scripts/guest/audio-start.sh "$RFS/tmp/T087-audio-start.sh" >/dev/null
"${A[@]}" push scripts/guest/pulse-lodos.pa "$RFS/usr/share/lodos/pulse-lodos.pa" >/dev/null
NATIVE_DIR=$("${A[@]}" shell "pm path $PKG | sed -n 's|^package:||; s|/base.apk$|/lib/arm64|p' | head -1" | tr -d '\r')
DATA_DIR=$("${A[@]}" shell "dumpsys package $PKG | sed -n 's/.*dataDir=//p' | head -1" | tr -d '\r')
for _ in $(seq 1 100); do
  if "${A[@]}" shell "test -S $DATA_DIR/files/run/audio.sock"; then break; fi
  sleep .1
done
"${A[@]}" shell "test -S $DATA_DIR/files/run/audio.sock"
EXTRA_BINDS="-b $DATA_DIR/files/run:/run/lodos -b $NATIVE_DIR/liblodos_audio_relay.so:/run/lodos-audio-relay" LODOS_AUDIO_RELAY=/run/lodos-audio-relay bash scripts/phone-run.sh \
  'set -e; /tmp/T087-audio-start.sh >/tmp/T087-pulse.log 2>&1 & START=$!; trap "kill $START 2>/dev/null || true; pkill -x pulseaudio 2>/dev/null || true" EXIT; for n in $(seq 100); do [ -S /run/lodos/pulse/native.sock ] && break; sleep .1; done; [ -S /run/lodos/pulse/native.sock ]; sox -q -n -r 48000 -c 2 -b 16 /tmp/T087-tone.wav synth 3 sine 440 vol 0.5; paplay -s unix:/run/lodos/pulse/native.sock -d lodos /tmp/T087-tone.wav' \
  >build/T087/tone.log 2>&1 &
TONE_PID=$!
sleep 1
"${A[@]}" shell dumpsys audio >"$OUT"
"${A[@]}" shell dumpsys media.audio_flinger >>"$OUT"
wait "$TONE_PID"
APP_UID=$("${A[@]}" shell dumpsys package "$PKG" | sed -n 's/.*appId=\([0-9]*\).*/\1/p' | head -1 | tr -d '\r')
if ! grep -Eiq "u/pid:${APP_UID}/.*state:started|uid[=: ]+${APP_UID}.*(active|started)" "$OUT"; then
  echo "No active playback track for $PKG uid=$APP_UID" >&2
  exit 1
fi
echo "AUDIO_TRACK_ACTIVE uid=$APP_UID"
if "${A[@]}" shell "test -f /data/data/$PKG/files/logs/audio.log"; then
  "${A[@]}" shell "cat /data/data/$PKG/files/logs/audio.log" | tee -a build/T087/audio.log
fi
"${A[@]}" shell am startservice -n "$PKG/.session.GuestSessionService" -a org.lodos.app.session.STOP >/dev/null 2>&1 || true
"${A[@]}" shell "pkill -f '$RFS/usr/bin/pulseaudio' 2>/dev/null || true; pkill -f lodos-audio 2>/dev/null || true; pkill -f proot 2>/dev/null || true"
if "${A[@]}" shell ps -A | grep -E '[l]odos-audio|[p]root'; then
  echo 'leftover guest audio process' >&2
  exit 1
fi
echo 'PHONE_AUDIO PASS'
