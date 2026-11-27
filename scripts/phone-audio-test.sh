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

bash scripts/phone-rootfs.sh
PKGS="dbus pulseaudio pulseaudio-utils sox" bash scripts/guest-setup.sh
./gradlew -p android :app:assembleDebug
"${A[@]}" install -r android/app/build/outputs/apk/debug/app-debug.apk

# Start the display host first; the service waits for its Wayland socket before
# starting AudioBridge and the app-uid proot guest.
"${A[@]}" shell am force-stop "$PKG"
"${A[@]}" shell am start -n "$PKG/.DisplayActivity" --ez autoclient false
for _ in $(seq 1 100); do
  if "${A[@]}" shell "test -S /data/data/$PKG/files/run/wayland-0"; then break; fi
  sleep .1
done
"${A[@]}" shell am start -n "$PKG/.MainActivity" --ez debug_start_guest_session true

# Wait for the managed guest's PulseAudio endpoint, then play a 3s 440 Hz tone
# in the guest rootfs while the APK-owned AAudio daemon is active.
for _ in $(seq 1 300); do
  if "${A[@]}" shell "test -S /data/data/$PKG/files/run/pulse/native.sock"; then break; fi
  sleep .1
done
"${A[@]}" shell "test -S /data/data/$PKG/files/run/pulse/native.sock" || {
  "${A[@]}" logcat -d -s LodOS.Session lodos-audio | tail -80
  exit 1
}
NATIVE_DIR=$("${A[@]}" shell "dumpsys package $PKG | sed -n 's/.*nativeLibraryDir=\([^ ]*\).*/\1/p' | head -1" | tr -d '\r')
EXTRA_BINDS="-b /data/data/$PKG/files/run:/run/lodos -b $NATIVE_DIR/liblodos_audio_relay.so:/run/lodos-audio-relay" bash scripts/phone-run.sh \
  'set -e; mkdir -p /usr/share/lodos; printf "%s\n" "load-module module-pipe-sink file=/run/lodos/pulse/sink.fifo sink_name=lodos format=s16le rate=48000 channels=2 use_system_clock_for_timing=yes" "load-module module-native-protocol-unix socket=/run/lodos/pulse/native.sock auth-anonymous=1" "load-module module-suspend-on-idle timeout=1" >/usr/share/lodos/pulse-lodos.pa; /run/lodos-audio-relay --fifo /run/lodos/pulse/sink.fifo --sock /run/lodos/audio.sock & RELAY=$!; pulseaudio -n --daemonize=no --exit-idle-time=-1 --use-pid-file=no --realtime=no --high-priority=no --disable-shm=yes --log-target=stderr --log-level=warn -F /usr/share/lodos/pulse-lodos.pa >/tmp/T087-pulse.log 2>&1 & PA=$!; for n in $(seq 100); do [ -S /run/lodos/pulse/native.sock ] && break; sleep .1; done; sox -q -n -r 48000 -c 2 -b 16 /tmp/T087-tone.wav synth 3 sine 440 vol 0.5; paplay -s unix:/run/lodos/pulse/native.sock -d lodos /tmp/T087-tone.wav; kill $RELAY $PA 2>/dev/null || true' \
  >build/T087/tone.log 2>&1 &
TONE_PID=$!
sleep 1
"${A[@]}" shell dumpsys audio >"$OUT"
"${A[@]}" shell dumpsys media.audio_flinger >>"$OUT"
wait "$TONE_PID"
UID=$(${A[@]} shell dumpsys package "$PKG" | sed -n 's/.*userId=\([0-9]*\).*/\1/p' | head -1 | tr -d '\r')
grep -Eiq "(uid|u)=${UID}.*(active|started)|(active|started).*(uid|u)=${UID}" "$OUT" || {
  echo "No active playback track for $PKG uid=$UID" >&2
  exit 1
}
echo "AUDIO_TRACK_ACTIVE uid=$UID"
if "${A[@]}" shell "test -f /data/data/$PKG/files/logs/audio.log"; then
  "${A[@]}" shell "cat /data/data/$PKG/files/logs/audio.log" | tee -a build/T087/audio.log
fi
"${A[@]}" shell am startservice -n "$PKG/.session.GuestSessionService" -a org.lodos.app.session.STOP >/dev/null 2>&1 || true
"${A[@]}" shell am force-stop "$PKG"
"${A[@]}" shell "pkill -f '$RFS/usr/bin/pulseaudio' 2>/dev/null || true; pkill -f lodos-audio 2>/dev/null || true; pkill -f proot 2>/dev/null || true"
if "${A[@]}" shell ps -A | grep -E '[l]odos-audio|[p]root'; then
  echo 'leftover guest audio process' >&2
  exit 1
fi
echo 'PHONE_AUDIO PASS'
