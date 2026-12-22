#!/usr/bin/env bash
# Known-colour pipeline test for tools/colortest via GameActivity/DXVK.
# Usage: phone-colortest.sh [no args]
# Needs: phone, gpu
# SPDX-License-Identifier: GPL-3.0-or-later
# T469: known-colour pipeline test. Runs tools/colortest (DX11 clear to pure red; phase1 R8G8B8A8, phase2 ResizeBuffers
# to B8G8R8A8 + new size) through the normal GameActivity/DXVK path and prints
#   COLORTEST phase1=R,G,B phase2=R,G,B COLORS_OK=<0|1>   (OK = both centre pixels R>200,G<60,B<60)
set -uo pipefail
export LC_ALL=C
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"; cd "$ROOT" || exit 1
source orch/env.sh
ADB=(adb); [[ -n "${ANDROID_SERIAL:-}" ]] && ADB+=( -s "$ANDROID_SERIAL" )
if command -v x86_64-w64-mingw32-gcc >/dev/null; then tools/colortest/build.sh || exit 1; else test -f build/colortest/colortest.exe || exit 1; fi
T=$(mktemp -d); trap 'rm -rf "$T"; "${ADB[@]}" shell am force-stop org.lodos.app >/dev/null 2>&1' EXIT
"${ADB[@]}" shell am force-stop org.lodos.app; sleep 2
"${ADB[@]}" shell "run-as org.lodos.app mkdir -p files/colortest"
"${ADB[@]}" shell "run-as org.lodos.app sh -c 'cat > files/colortest/colortest.exe'" < build/colortest/colortest.exe
"${ADB[@]}" shell "run-as org.lodos.app sh -c 'cd files/colortest && rm -f phase1 phase2 done adapter err_resize'"
"${ADB[@]}" shell am start -n org.lodos.app/.GameActivity --es game_profile "'{\"dxvkVersion\":\"2.6.1-gplasync\"}'" --es exe /data/user/0/org.lodos.app/files/colortest/colortest.exe >/dev/null
px() { python3 -I - "$1" <<'PY'
import sys
from PIL import Image
im=Image.open(sys.argv[1]).convert("RGB"); w,h=im.size
# left half = attachment clear, right half = shader draw; report the less-red one
p=[im.getpixel((int(w*x),h//2)) for x in (.35,.65)]
print("%d,%d,%d"%min(p,key=lambda c:c[0]-c[2]))
PY
}
res=("?,?,?" "?,?,?")
for ph in 1 2; do
  for _ in $(seq 1 90); do "${ADB[@]}" shell "run-as org.lodos.app test -e files/colortest/phase$ph" && break; sleep 1; done
  "${ADB[@]}" shell "run-as org.lodos.app test -e files/colortest/phase$ph" || break
  sleep 4
  scripts/lodos-screencap.sh "$T/p$ph.png" >/dev/null 2>&1 && res[$((ph-1))]=$(px "$T/p$ph.png")
  [[ -n "${COLORTEST_KEEP:-}" ]] && cp "$T/p$ph.png" "$COLORTEST_KEEP.p$ph.png" 2>/dev/null
done
echo "adapter=$("${ADB[@]}" shell "run-as org.lodos.app cat files/colortest/adapter" 2>/dev/null | tr -d '\r')"
ok=1
for p in "${res[@]}"; do IFS=, read -r r g b <<<"$p"
  [[ "$r" =~ ^[0-9]+$ ]] && (( r > 200 && g < 60 && b < 60 )) || ok=0; done
echo "COLORTEST phase1=${res[0]} phase2=${res[1]} COLORS_OK=$ok"
(( ok ))
