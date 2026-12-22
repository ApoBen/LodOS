#!/usr/bin/env bash
# Verify GameNative inputcontrols (virtual/physical gamepad) + TouchpadView pointer in GameActivity/Wine.
# Usage: ANDROID_SERIAL=<phone> bash scripts/phone-input-test.sh
# Needs: phone, adb, ADB_SERIAL environment, GameNative runtime staged, Hades game

# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
set -euo pipefail
export LC_ALL=C
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
source orch/env.sh

ADB=(adb); [[ -n "${ANDROID_SERIAL:-}" ]] && ADB+=( -s "$ANDROID_SERIAL" )
PKG=org.lodos.app
APK=android/app/build/outputs/apk/debug/app-debug.apk
PROBE_BIN=build/T436/input_probe.exe
REMOTE_DIR=/data/local/tmp/lodos/T436
APP_PROBE_REL=files/gn/input_probe.exe
APP_LOG_REL=files/gn/input_probe.log
LOGFILE=$(mktemp)
LOG_PID=

cleanup() {
  set +e
  [[ -n "$LOG_PID" ]] && kill "$LOG_PID" 2>/dev/null || true
  rm -f "$LOGFILE"
  "${ADB[@]}" shell am force-stop "$PKG" >/dev/null 2>&1 || true
}
trap cleanup EXIT INT TERM

mkdir -p build/T436 docs/screens
x86_64-w64-mingw32-gcc -O2 -Wall -Wextra -mwindows tests/wine/input_probe.c -o "$PROBE_BIN" -lgdi32

./android/gradlew -p android :app:assembleDebug
"${ADB[@]}" install -r "$APK" >/dev/null

# Ensure Proton 11 + GameNative runtime is staged (reusing T440 staging if absent).
if ! "${ADB[@]}" shell run-as "$PKG" test -x files/gn/imagefs/opt/wine/bin/wine; then
  STAGE=build/T440/stage
  [[ -x "$STAGE/wine/lib/wine/aarch64-unix/wine" && -f "$STAGE/imagefs/home/xuser/.wine/system.reg" ]] || {
    echo 'Proton 11 stage missing; run scripts/phone-winlator.sh first' >&2
    exit 1
  }
  tar -C "$STAGE" --exclude='./imagefs/usr/lib/libc.so' --exclude='./imagefs/usr/lib/libdl.so' --exclude='./imagefs/usr/lib/libm.so' \
    --exclude='./imagefs/home/xuser/.wine/dosdevices/c:' --exclude='./imagefs/home/xuser/.wine/dosdevices/d:' \
    --exclude='./imagefs/home/xuser/.wine/dosdevices/e:' --exclude='./imagefs/home/xuser/.wine/dosdevices/z:' -cf - . \
    | "${ADB[@]}" shell "run-as $PKG sh -c 'mkdir -p files/gn && tar -C files/gn -xf - && rm -f files/gn/imagefs/usr/lib/libc.so files/gn/imagefs/usr/lib/libdl.so files/gn/imagefs/usr/lib/libm.so files/gn/imagefs/home/xuser/.wine/dosdevices/c: files/gn/imagefs/home/xuser/.wine/dosdevices/d: files/gn/imagefs/home/xuser/.wine/dosdevices/e: files/gn/imagefs/home/xuser/.wine/dosdevices/z: && ln -s /system/lib64/libc.so files/gn/imagefs/usr/lib/libc.so && ln -s /system/lib64/libdl.so files/gn/imagefs/usr/lib/libdl.so && ln -s /system/lib64/libm.so files/gn/imagefs/usr/lib/libm.so && mkdir -p files/gn/imagefs/home/xuser/.wine/drive_d files/gn/imagefs/home/xuser/.wine/drive_e && ln -s ../drive_c files/gn/imagefs/home/xuser/.wine/dosdevices/c: && ln -s ../drive_d files/gn/imagefs/home/xuser/.wine/dosdevices/d: && ln -s ../drive_e files/gn/imagefs/home/xuser/.wine/dosdevices/e: && ln -sfn / files/gn/imagefs/home/xuser/.wine/dosdevices/z:'"
fi

# Push the Win32 input probe into the app's staged gn directory.
"${ADB[@]}" shell "run-as $PKG sh -c 'mkdir -p files/gn && rm -f $APP_LOG_REL && cat > $APP_PROBE_REL'" < "$PROBE_BIN"
APP_FILES=$("${ADB[@]}" shell run-as "$PKG" pwd | tr -d '\r')
REMOTE_EXE="$APP_FILES/$APP_PROBE_REL"

"${ADB[@]}" shell mkdir -p "$REMOTE_DIR"
"${ADB[@]}" shell am force-stop "$PKG"
bash "$(git rev-parse --show-toplevel)/scripts/logcat-rotate.sh" "${ADB[@]}"
"${ADB[@]}" logcat -v time -s T410-Hades:I WinHandler:I evshim:I '*:S' > "$LOGFILE" &
LOG_PID=$!

"${ADB[@]}" shell am start -W -n "$PKG/.GameActivity" --es exe "$REMOTE_EXE" >/dev/null

ready=0
for _ in $(seq 1 90); do
  PROBE_LOG=$("${ADB[@]}" shell run-as "$PKG" cat "$APP_LOG_REL" 2>/dev/null | tr -d '\r' || true)
  if grep -q 'PROBE_READY=1' <<<"$PROBE_LOG" && grep -q 'HADES_WINDOW=1' "$LOGFILE" 2>/dev/null; then
    ready=1
    break
  fi
  "${ADB[@]}" shell pidof "$PKG" >/dev/null || { tail -40 "$LOGFILE"; echo 'GameActivity exited during startup' >&2; exit 1; }
  sleep 1
done
if [[ "$ready" -ne 1 ]]; then
  tail -40 "$LOGFILE"
  echo 'input_probe did not become ready' >&2
  exit 1
fi

sleep 2
scripts/lodos-screencap.sh docs/screens/T436-vpad.png

# Compute landscape screen coordinates (GameActivity locks landscape).
size=$("${ADB[@]}" shell wm size | sed -nE 's/.*Physical size: ([0-9]+)x([0-9]+).*/\1 \2/p' | head -1 | tr -d '\r')
read -r w0 h0 <<<"$size"
if (( w0 >= h0 )); then
  WIDTH=$w0; HEIGHT=$h0
else
  WIDTH=$h0; HEIGHT=$w0
fi

CTRL_COUNT=$(sed -n 's/.*INPUT_CONTROLLER_COUNT=\([0-9]*\).*/\1/p' "$LOGFILE" | tail -1)
if [[ -n "$CTRL_COUNT" && "$CTRL_COUNT" -gt 0 ]]; then
  GAMEPAD_SOURCE=physical
else
  GAMEPAD_SOURCE=injected
fi

# 1. Tap center of screen (empty area between controls) -> TouchpadView -> X11 WM_LBUTTONDOWN.
CENTER_X=$((WIDTH / 2))
CENTER_Y=$((HEIGHT / 2))
"${ADB[@]}" shell input tap "$CENTER_X" "$CENTER_Y"
sleep 1

# 2. Tap virtual gamepad A button (controls-0.icp: x=0.8721, y=0.5333) -> InputControlsView -> WinHandler -> evshim -> XInputGetState.
BTN_A_X=$(python3 -c "print(int($WIDTH * 0.8721))")
BTN_A_Y=$(python3 -c "print(int($HEIGHT * 0.5333))")
"${ADB[@]}" shell input swipe "$BTN_A_X" "$BTN_A_Y" "$BTN_A_X" "$BTN_A_Y" 250
sleep 1

# 3. Also send a keyboard event to verify Android keyboard -> X11 WM_KEYDOWN.
"${ADB[@]}" shell input keyevent 29

seen_gp=0
seen_ptr=0
PROBE_LOG=""
for _ in $(seq 1 20); do
  PROBE_LOG=$("${ADB[@]}" shell run-as "$PKG" cat "$APP_LOG_REL" 2>/dev/null | tr -d '\r' || true)
  grep -q 'PROBE_GAMEPAD_SEEN=1' <<<"$PROBE_LOG" && seen_gp=1 || true
  grep -q 'PROBE_POINTER_CLICK=1' <<<"$PROBE_LOG" && seen_ptr=1 || true
  if [[ "$seen_gp" -eq 1 && "$seen_ptr" -eq 1 ]]; then
    break
  fi
  sleep 1
done

echo "$PROBE_LOG"
echo "GAMEPAD_SEEN_BY_WINE=$seen_gp"
echo "POINTER_CLICK=$seen_ptr"
echo "GAMEPAD_SOURCE=$GAMEPAD_SOURCE"

[[ "$seen_gp" -eq 1 && "$seen_ptr" -eq 1 ]]
