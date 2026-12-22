#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Purpose: stage the GameNative/Proton Winlator-style runtime (imagefs + wine) on the phone and launch GameActivity.
# Usage: bash scripts/phone-winlator.sh   (needs build/research/imagefs/imagefs_bionic.txz + proton .wcp; env: ANDROID_SERIAL)
# Needs: phone
set -euo pipefail
export LC_ALL=C
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
source orch/env.sh
ADB=(adb); [[ -n "${ANDROID_SERIAL:-}" ]] && ADB+=( -s "$ANDROID_SERIAL" )
PKG=org.lodos.app
APK=android/app/build/outputs/apk/debug/app-debug.apk
STAGE=build/T440/stage
REMOTE=/data/local/tmp/lodos/T440
mkdir -p docs/screens

IMAGE=build/research/imagefs/imagefs_bionic.txz
PROTON=build/research/wcp/proton-11.0-2-arm64ec-13.wcp
[[ -f "$IMAGE" && -f "$PROTON" ]] || { echo 'missing T442/T443 GameNative archives' >&2; exit 1; }
PROTON_STAGE=build/T440/proton11
rm -rf "$STAGE" "$PROTON_STAGE"
mkdir -p "$STAGE/imagefs" "$STAGE/wine" "$PROTON_STAGE"
tar -xJf "$IMAGE" --exclude='./usr/lib/libc.so' --exclude='./usr/lib/libdl.so' --exclude='./usr/lib/libm.so' -C "$STAGE/imagefs"
zstd -dc "$PROTON" | tar --no-same-owner -xf - -C "$PROTON_STAGE"
cp -a "$PROTON_STAGE/bin" "$PROTON_STAGE/lib" "$PROTON_STAGE/share" "$STAGE/wine/"
mkdir -p "$STAGE/imagefs/home/xuser"
tar -xJf "$PROTON_STAGE/prefixPack.txz" -C "$STAGE/imagefs/home/xuser"
[[ -x "$STAGE/wine/lib/wine/aarch64-unix/wine" && -f "$STAGE/imagefs/home/xuser/.wine/system.reg" ]] || { echo 'incomplete GameNative runtime stage' >&2; exit 1; }
SYSTEM32="$STAGE/imagefs/home/xuser/.wine/drive_c/windows/system32"
mkdir -p "$SYSTEM32"
for dll in "$STAGE"/wine/lib/wine/aarch64-windows/*.{dll,exe,drv}; do
  [[ -f "$dll" ]] && ln -sfn "../../../../../../opt/wine/lib/wine/aarch64-windows/${dll##*/}" "$SYSTEM32/${dll##*/}"
done
[[ -L "$SYSTEM32/cryptbase.dll" ]] || { echo 'missing Proton cryptbase.dll' >&2; exit 1; }
rm -rf "$STAGE/imagefs/usr/lib/wine"
rm -rf "$STAGE/imagefs/opt/wine"
ln -sfn ../../wine "$STAGE/imagefs/opt/wine"
ln -sfn ../../../wine/lib/wine "$STAGE/imagefs/usr/lib/wine"
rm -f "$STAGE/imagefs/usr/lib/libc.so" "$STAGE/imagefs/usr/lib/libdl.so" "$STAGE/imagefs/usr/lib/libm.so"
ln -s /system/lib64/libc.so "$STAGE/imagefs/usr/lib/libc.so"
ln -s /system/lib64/libdl.so "$STAGE/imagefs/usr/lib/libdl.so"
ln -s /system/lib64/libm.so "$STAGE/imagefs/usr/lib/libm.so"
./android/gradlew -p android :app:assembleDebug
"${ADB[@]}" install -r "$APK" >/dev/null
"${ADB[@]}" shell mkdir -p "$REMOTE"
tar -C "$STAGE" --exclude='./imagefs/usr/lib/libc.so' --exclude='./imagefs/usr/lib/libdl.so' --exclude='./imagefs/usr/lib/libm.so' --exclude='./imagefs/home/xuser/.wine/dosdevices/c:' --exclude='./imagefs/home/xuser/.wine/dosdevices/d:' --exclude='./imagefs/home/xuser/.wine/dosdevices/e:' --exclude='./imagefs/home/xuser/.wine/dosdevices/z:' -cf - . | "${ADB[@]}" shell "run-as $PKG sh -c 'mkdir -p files/gn && tar -C files/gn -xf - && rm -f files/gn/imagefs/usr/lib/libc.so files/gn/imagefs/usr/lib/libdl.so files/gn/imagefs/usr/lib/libm.so files/gn/imagefs/home/xuser/.wine/dosdevices/c: files/gn/imagefs/home/xuser/.wine/dosdevices/d: files/gn/imagefs/home/xuser/.wine/dosdevices/e: files/gn/imagefs/home/xuser/.wine/dosdevices/z: && ln -s /system/lib64/libc.so files/gn/imagefs/usr/lib/libc.so && ln -s /system/lib64/libdl.so files/gn/imagefs/usr/lib/libdl.so && ln -s /system/lib64/libm.so files/gn/imagefs/usr/lib/libm.so && mkdir -p files/gn/imagefs/home/xuser/.wine/drive_d files/gn/imagefs/home/xuser/.wine/drive_e && ln -s ../drive_c files/gn/imagefs/home/xuser/.wine/dosdevices/c: && ln -s ../drive_d files/gn/imagefs/home/xuser/.wine/dosdevices/d: && ln -s ../drive_e files/gn/imagefs/home/xuser/.wine/dosdevices/e: && ln -s ../../../.. files/gn/imagefs/home/xuser/.wine/dosdevices/z:'"
"${ADB[@]}" shell am force-stop "$PKG"
bash "$(git rev-parse --show-toplevel)/scripts/logcat-rotate.sh" "${ADB[@]}"
"${ADB[@]}" shell am start -W -n "$PKG/.GameActivity" >/dev/null
sleep 30
scripts/lodos-screencap.sh docs/screens/T440-winecfg.png
LOG=$("${ADB[@]}" logcat -d -s T440-Wine:I '*:S' | tr -d '\r')
grep -q 'mapped=' <<<"$LOG" && echo WINE_WINDOW=1 || { echo WINE_WINDOW=0; exit 1; }
grep -m1 'WINE_VER=' <<<"$LOG" | sed 's/.*WINE_VER=wine-/WINE_VER=/'
