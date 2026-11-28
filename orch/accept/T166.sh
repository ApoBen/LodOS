#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
adb get-state | grep -q device || { echo "no phone"; exit 1; }
grep -q 'LODOS_IME_LOG' native/lodos-ime/src/*.rs
grep -q 'lodos_debug_ime_commit\|DEBUG_IME' android/app/src/main/java/org/lodos/app/DisplayActivity.kt
O=$(timeout 30m bash scripts/phone-ime-e2e.sh 2>&1) || { tail -40 <<<"$O"; echo "script rc!=0"; exit 1; }
P=$(grep -Eo 'IME_E2E_LOG_PATH=[^ ]+' <<<"$O" | tail -1 | cut -d= -f2-); [ -n "$P" ] || { echo "no log path"; exit 1; }
L=$(adb shell run-as org.lodos.app cat "$P" 2>&1 | tr -d '\r'); echo "$L" | tail -10
grep -q '^activate' <<<"$L" || { echo "no text-input focus (activate) in guest"; exit 1; }
grep -q '^recv commit ğşıİ abc' <<<"$L" || { echo "socket commit not received"; exit 1; }
grep -qE '^im commit_string ğşıİ abc serial=[0-9]+' <<<"$L" || { echo "no input-method-v2 commit"; exit 1; }
test -s docs/screens/T166-ime.png
ps=$(adb shell 'ps -A -o NAME' | tr -d '\r'); grep -qx 'lodos-ime\|liblodos_ime.so' <<<"$ps" || echo "warn: lodos-ime not in ps"
echo PASS
