#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Purpose: test squeekboard on phosh (T147)
# Test squeekboard on phosh (T147)
# Usage: [ctl W H outdir run] (called by pc-desktop.sh)
# Needs: pc (guest phosh)
# T147 PC squeekboard smoke driver. Args: ctl W H outdir run
set -euo pipefail
CTL=$1; W=$2; H=$3; OUT=$4; RUN=$5
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"; cd "$ROOT"
wl() { python3 -I tools/wlctl.py "$CTL" "$@"; }
gwlr() { XDG_RUNTIME_DIR=$RUN bash scripts/pc-guest.sh run /usr/bin/env WAYLAND_DISPLAY=wayland-0 wlrctl "$@" 2>/dev/null; }

# Unlock via the same keypad sequence used by the apps mode.
wl swipe "$((W / 2))" "$((H * 94 / 100))" "$((W / 2))" "$((H * 19 / 100))" 400
sleep 1
wl tap "$((W * 38 / 100))" "$((H * 464 / 1000))"
sleep 0.3
wl tap "$((W / 2))" "$((H * 682 / 1000))"
sleep 3

# lodos-osk.service starts squeekboard inside the same proot session as phosh.
sleep 2
SPID=$(pgrep -x squeekboard | head -1 || true)
[ -n "$SPID" ] || {
  echo "squeekboard process missing; init log:" >&2
  cat "$RUN/../lodos-desk/init.log" >&2 2>/dev/null || true
  cat "$OUT/guest.log" >&2
  exit 1
}
echo "OSK squeekboard pid=$SPID"
wl dump "$OUT/T147-before.ppm"

# Launch through Phosh's app grid, as in the T050 app smoke path.
wl tap "$((W / 2))" "$((H * 154 / 1000))"; sleep 1
wl tap "$((W / 2))" "$((H * 45 / 1000))"; sleep 0.5
wl type "text editor"; sleep 1
wl tap "$((W * 7 / 100))" "$((H * 91 / 1000))"
for _ in $(seq 50); do
  gwlr toplevel list | grep -qi 'texteditor' && break
  sleep 0.1
done
gwlr toplevel list | grep -qi 'texteditor' || { echo "gnome-text-editor did not map" >&2; exit 1; }
sleep 1
wl tap "$((W / 2))" "$((H / 2))"
sleep 3
wl dump "$OUT/T147-after.ppm"
python3 -I scripts/ppm2png.py "$OUT/T147-after.ppm" docs/screens/T147-osk.png

bottom_diff() {
 python3 -I - "$1" "$2" <<'PY'
import sys
def read(p):
 b=open(p,'rb').read().split(b'\n',3); w,h=map(int,b[1].split()); return w,h,b[3]
w,h,a=read(sys.argv[1]); _,_,b=read(sys.argv[2]); y0=3*h//5; stride=max(1,(w*(h-y0))//50000)
indices=[(y*w+x)*3+c for y in range(y0,h) for x in range(w) for c in range(3)]
s=indices[::stride]; print(sum(a[i]!=b[i] for i in s)/len(s))
PY
}
D=$(bottom_diff "$OUT/T147-before.ppm" "$OUT/T147-after.ppm")
echo "OSK diff_bottom=$D"
# Switch squeekboard's layout as a user would: globe key opens the layout popover, then tap "Turkish".
wl tap "$((W * 171 / 720))" "$((H * 1532 / 1600))"
sleep 1
wl tap "$((W * 160 / 720))" "$((H * 1357 / 1600))"
sleep 2
wl dump "$OUT/T147-tr.ppm"
python3 -I scripts/ppm2png.py "$OUT/T147-tr.ppm" docs/screens/T147-osk-tr.png
TD=$(bottom_diff "$OUT/T147-after.ppm" "$OUT/T147-tr.ppm")
python3 -I -c 'import sys; sys.exit(0 if float(sys.argv[1])>0.02 else 1)' "$TD" && echo "OSK tr ok"

gwlr toplevel close app_id:org.gnome.TextEditor || true
sleep 1
