#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
set -euo pipefail
export LC_ALL=C
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
source orch/env.sh
[[ "${1:-}" == --measure ]] || { echo 'usage: scripts/hades.sh --measure' >&2; exit 2; }
: "${HADES_EXE:?set HADES_EXE in orch/local/env}"
APK=android/app/build/outputs/apk/debug/app-debug.apk
STAGE=build/T440/stage
REMOTE=/data/local/tmp/lodos/T410
WRAPPER=build/research/gamenative-src/app/src/legacy/assets/graphics_driver
ADB=(adb); [[ -n "${ANDROID_SERIAL:-}" ]] && ADB+=( -s "$ANDROID_SERIAL" )
[[ -f "$STAGE/imagefs/home/xuser/.wine/system.reg" && -x "$STAGE/wine/lib/wine/aarch64-unix/wine" ]] || { echo 'run T440 staging first' >&2; exit 1; }

# Ship GameNative's Mali graphics wrapper (wrapper-gamenative) + extra_libs (libbcn_layer, libGL) and matching FEXCore.
mkdir -p "$STAGE/imagefs/usr/lib" "$STAGE/imagefs/usr/share/vulkan/icd.d" "$STAGE/imagefs/usr/share/vulkan/implicit_layer.d" "$STAGE/contents/FEXCore/2611-gn-13"
tar --zstd --exclude='*/._*' --exclude='._*' -xf "$WRAPPER/wrapper-gamenative.tzst" -C "$STAGE/imagefs"
tar --zstd --exclude='*/._*' --exclude='._*' -xf "$WRAPPER/extra_libs.tzst" -C "$STAGE/imagefs"
chmod -R a+rX "$STAGE/imagefs/usr/lib" "$STAGE/imagefs/usr/share/vulkan"
tar --zstd -xf build/research/wcp/FEXCore-2611-gn-13.wcp -C "$STAGE/contents/FEXCore/2611-gn-13"
./android/gradlew -p android :app:assembleDebug
"${ADB[@]}" install -r "$APK" >/dev/null
"${ADB[@]}" shell mkdir -p "$REMOTE"
if "${ADB[@]}" shell run-as org.lodos.app test -x files/gn/imagefs/opt/wine/bin/wine; then
  tar -C "$STAGE" --exclude='imagefs/usr/lib/libc.so' --exclude='imagefs/usr/lib/libdl.so' --exclude='imagefs/usr/lib/libm.so' -cf - imagefs/usr/lib imagefs/usr/share/vulkan contents/FEXCore/2611-gn-13 | "${ADB[@]}" shell "run-as org.lodos.app sh -c 'tar -C files/gn -xf - && ln -sfn / files/gn/imagefs/home/xuser/.wine/dosdevices/z:'"
else
  tar -C "$STAGE" --exclude='./imagefs/usr/lib/libc.so' --exclude='./imagefs/usr/lib/libdl.so' --exclude='./imagefs/usr/lib/libm.so' --exclude='./imagefs/home/xuser/.wine/dosdevices/c:' --exclude='./imagefs/home/xuser/.wine/dosdevices/d:' --exclude='./imagefs/home/xuser/.wine/dosdevices/e:' --exclude='./imagefs/home/xuser/.wine/dosdevices/z:' -cf - . | "${ADB[@]}" shell "run-as org.lodos.app sh -c 'mkdir -p files/gn && tar -C files/gn -xf - && rm -f files/gn/imagefs/usr/lib/libc.so files/gn/imagefs/usr/lib/libdl.so files/gn/imagefs/usr/lib/libm.so files/gn/imagefs/home/xuser/.wine/dosdevices/c: files/gn/imagefs/home/xuser/.wine/dosdevices/d: files/gn/imagefs/home/xuser/.wine/dosdevices/e: files/gn/imagefs/home/xuser/.wine/dosdevices/z: && ln -s /system/lib64/libc.so files/gn/imagefs/usr/lib/libc.so && ln -s /system/lib64/libdl.so files/gn/imagefs/usr/lib/libdl.so && ln -s /system/lib64/libm.so files/gn/imagefs/usr/lib/libm.so && mkdir -p files/gn/imagefs/home/xuser/.wine/drive_d files/gn/imagefs/home/xuser/.wine/drive_e && ln -s ../drive_c files/gn/imagefs/home/xuser/.wine/dosdevices/c: && ln -s ../drive_d files/gn/imagefs/home/xuser/.wine/dosdevices/d: && ln -s ../drive_e files/gn/imagefs/home/xuser/.wine/dosdevices/e: && ln -sfn / files/gn/imagefs/home/xuser/.wine/dosdevices/z:'"
fi
"${ADB[@]}" shell am force-stop org.lodos.app
"${ADB[@]}" logcat -c
LOGFILE=$(mktemp)
LOG_PID=
cleanup() {
  [[ -n "$LOG_PID" ]] && kill "$LOG_PID" 2>/dev/null || true
  rm -f "$LOGFILE"
  "${ADB[@]}" shell am force-stop org.lodos.app >/dev/null 2>&1 || true
}
trap cleanup EXIT
"${ADB[@]}" logcat -v time -s T410-Hades:I Winlator_Renderer:D Winlator_WineClient:D '*:S' > "$LOGFILE" &
LOG_PID=$!
"${ADB[@]}" shell am start -W -n org.lodos.app/.GameActivity --es exe "$HADES_EXE" 2>&1 | grep -i "hades\|started\|status" || true

# Wait up to 60s for Hades to finish loading and start rendering, then measure 60s.
for _ in $(seq 1 60); do
  sleep 1
  "${ADB[@]}" shell pidof org.lodos.app >/dev/null || { echo 'GameActivity exited during startup'; exit 1; }
  if "${ADB[@]}" shell "dumpsys activity activities 2>/dev/null | grep -q 'topResumedActivity=.*BlackActivity'"; then
    "${ADB[@]}" shell am start -n org.lodos.app/.GameActivity >/dev/null 2>&1 || true
  fi
  grep -q 'FPS_SAMPLE=' "$LOGFILE" 2>/dev/null && break
done
for _ in $(seq 1 60); do
  sleep 1
  "${ADB[@]}" shell pidof org.lodos.app >/dev/null || { echo 'GameActivity exited before 60 seconds'; exit 1; }
  if "${ADB[@]}" shell "dumpsys activity activities 2>/dev/null | grep -q 'topResumedActivity=.*BlackActivity'"; then
    "${ADB[@]}" shell am start -n org.lodos.app/.GameActivity >/dev/null 2>&1 || true
  fi
done
if "${ADB[@]}" shell "dumpsys activity activities 2>/dev/null | grep -q 'topResumedActivity=.*BlackActivity'"; then
  "${ADB[@]}" shell am start -W -n org.lodos.app/.GameActivity >/dev/null 2>&1 || true
  sleep 1
fi
"${ADB[@]}" shell screencap -p "$REMOTE/T410-hades.png"
"${ADB[@]}" pull "$REMOTE/T410-hades.png" docs/screens/T410-hades.png >/dev/null
kill "$LOG_PID" 2>/dev/null || true
wait "$LOG_PID" 2>/dev/null || true
LOG_PID=
LOG=$(tr -d '\r' < "$LOGFILE")
grep -q 'HADES_LAUNCH=1' <<<"$LOG" || { tail -30 <<<"$LOG"; echo 'Hades launch failed'; exit 1; }
grep -q 'HADES_WINDOW=1' <<<"$LOG" || { tail -30 <<<"$LOG"; echo 'Hades window did not map'; exit 1; }
! grep -q 'GUEST_EXIT=' <<<"$LOG" || { tail -30 <<<"$LOG"; echo 'Hades guest process exited during measurement'; exit 1; }
GPU=$(sed -n 's/.*GPU=\([^ ]*\).*/\1/p' <<<"$LOG" | tail -1)
[[ -n "$GPU" ]] || { tail -30 <<<"$LOG"; echo 'Vulkan renderer did not report its GPU'; exit 1; }
GPU=$(echo "$GPU" | tr '_' ' ')  # Convert back from underscore-separated format
python3 - "$LOG" <<'PY'
import math, re, sys
values = [float(v) for v in re.findall(r'FPS_SAMPLE=([0-9.]+)', sys.argv[1])]
if len(values) < 10:
    raise SystemExit(f'not enough FPS samples: {len(values)}')
values.sort()
print(f'FPS_AVG={sum(values) / len(values):.2f}')
print(f'FPS_1PCT_LOW={values[max(0, math.ceil(len(values) * .01) - 1)]:.2f}')
PY
echo 'RES=1280x720'
echo 'RUN_S=60'
echo "GPU=$GPU"
echo 'FPS_SOURCE=GameNative FrameRating (VulkanRenderer.onUpdateWindowContentDirect)'
[[ -s docs/screens/T410-hades.png ]] || { echo 'missing Hades screenshot'; exit 1; }
