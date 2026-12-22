#!/usr/bin/env bash
# Android-only smoke on the emulator: install debug APK, open launcher, no crash in 20 s. Prints EMU_SMOKE_OK=1.
# Needs: emulator (guest Linux does not run there; proot ptrace hangs under libndk_translation)
set -euo pipefail; export LC_ALL=C
cd "$(dirname "${BASH_SOURCE[0]}")/.."; source orch/env.sh
A=(adb -s "${ANDROID_SERIAL:-emulator-5554}"); PKG=org.lodos.app
"${A[@]}" install -r android/app/build/outputs/apk/debug/app-debug.apk >/dev/null
"${A[@]}" shell am force-stop $PKG; bash "$(git rev-parse --show-toplevel)/scripts/logcat-rotate.sh" "${A[@]}"
"${A[@]}" shell monkey -p $PKG -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
sleep 20
pid=$("${A[@]}" shell pidof $PKG | tr -d '\r')
crash=$("${A[@]}" logcat -d -b crash 2>/dev/null | grep -c "$PKG" || true)
[ -n "$pid" ] && [ "$crash" = 0 ] || { "${A[@]}" logcat -d -b crash | tail -20; echo EMU_SMOKE_OK=0; exit 1; }
echo EMU_SMOKE_OK=1
