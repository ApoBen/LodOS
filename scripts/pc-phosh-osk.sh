#!/usr/bin/env bash
# T147 PC squeekboard smoke driver. Args: ctl W H outdir run
set -euo pipefail
CTL=$1; W=$2; H=$3; OUT=$4; RUN=$5
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"; cd "$ROOT"
wl() { python3 -I tools/wlctl.py "$CTL" "$@"; }
guest() { XDG_RUNTIME_DIR=$RUN bash scripts/pc-guest.sh run /usr/bin/env \
  XDG_RUNTIME_DIR=/run/host-xdg WAYLAND_DISPLAY=/run/host-xdg/wayland-0 GDK_BACKEND=wayland DISPLAY= \
  XDG_CURRENT_DESKTOP=Phosh:GNOME XDG_SESSION_TYPE=wayland XDG_SESSION_DESKTOP=phosh \
  DBUS_SYSTEM_BUS_ADDRESS=unix:path=/run/dbus/system_bus_socket \
  DBUS_SESSION_BUS_ADDRESS=unix:path=/run/lodos/session_bus \
  GSETTINGS_BACKEND=dconf "$@"; }
gwlr() { XDG_RUNTIME_DIR=$RUN bash scripts/pc-guest.sh run /usr/bin/env WAYLAND_DISPLAY=wayland-0 wlrctl "$@" 2>/dev/null; }
cleanup_osk() {
  [ -n "${EDITOR_PID:-}" ] && { kill -TERM -- -"$EDITOR_PID" 2>/dev/null || true; wait "$EDITOR_PID" 2>/dev/null || true; }
  [ -n "${OSK_PID:-}" ] && { kill -TERM -- -"$OSK_PID" 2>/dev/null || true; wait "$OSK_PID" 2>/dev/null || true; }
}
EDITOR_PID=; OSK_PID=; trap cleanup_osk EXIT

# Unlock via the same keypad sequence used by the apps mode.
wl swipe "$((W / 2))" "$((H * 94 / 100))" "$((W / 2))" "$((H * 19 / 100))" 400
sleep 1
wl tap "$((W * 38 / 100))" "$((H * 464 / 1000))"
sleep 0.3
wl tap "$((W / 2))" "$((H * 682 / 1000))"
sleep 3

guest gsettings set org.gnome.desktop.a11y.applications screen-keyboard-enabled true
guest gsettings set org.gnome.desktop.input-sources sources "[('xkb','us'),('xkb','tr')]"
for _ in $(seq 50); do [ -S "$RUN/wayland-0" ] && break; sleep 0.1; done
[ -S "$RUN/wayland-0" ] || { echo "phoc wayland-0 socket missing at $RUN/wayland-0" >&2; exit 1; }
setsid bash scripts/pc-guest.sh run /usr/bin/env XDG_RUNTIME_DIR=/run/host-xdg \
  WAYLAND_DISPLAY=/run/host-xdg/wayland-0 GDK_BACKEND=wayland DISPLAY= \
  XDG_CURRENT_DESKTOP=Phosh:GNOME XDG_SESSION_TYPE=wayland XDG_SESSION_DESKTOP=phosh \
  DBUS_SYSTEM_BUS_ADDRESS=unix:path=/run/dbus/system_bus_socket \
  DBUS_SESSION_BUS_ADDRESS=unix:path=/run/lodos/session_bus GSETTINGS_BACKEND=dconf \
  squeekboard >"$OUT/squeekboard.log" 2>&1 &
OSK_PID=$!
sleep 2
SPID=$(python3 -I - "$OSK_PID" <<'PY'
import os,sys
root=int(sys.argv[1]); todo=[root]; seen=set()
while todo:
 p=todo.pop()
 if p in seen: continue
 seen.add(p)
 try:
  comm=open(f'/proc/{p}/comm').read().strip()
  if comm.startswith('squeekboard'): print(p); break
  todo += [int(x) for x in os.listdir('/proc') if x.isdigit() and open(f'/proc/{x}/stat').read().rfind(')')>=0 and int(open(f'/proc/{x}/stat').read().split(') ',1)[1].split()[1])==p]
 except (OSError,ValueError,IndexError): pass
PY
)
[ -n "$SPID" ] || { cat "$OUT/squeekboard.log" >&2; echo "squeekboard process missing" >&2; exit 1; }
echo "OSK squeekboard pid=$SPID"
wl dump "$OUT/T147-before.ppm"

setsid bash scripts/pc-guest.sh run /usr/bin/env XDG_RUNTIME_DIR=/run/host-xdg \
  WAYLAND_DISPLAY=/run/host-xdg/wayland-0 GDK_BACKEND=wayland DISPLAY= \
  DBUS_SESSION_BUS_ADDRESS=unix:path=/run/lodos/session_bus GSETTINGS_BACKEND=dconf \
  gnome-text-editor >"$OUT/editor.log" 2>&1 &
EDITOR_PID=$!
for _ in $(seq 50); do
  gwlr toplevel list | grep -qi 'texteditor' && break
  kill -0 "$EDITOR_PID" 2>/dev/null || { cat "$OUT/editor.log" >&2; exit 1; }
  sleep 0.1
done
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
guest gsettings set org.gnome.desktop.input-sources current 1
sleep 2
wl dump "$OUT/T147-tr.ppm"
python3 -I scripts/ppm2png.py "$OUT/T147-tr.ppm" docs/screens/T147-osk-tr.png
TD=$(bottom_diff "$OUT/T147-after.ppm" "$OUT/T147-tr.ppm")
python3 -I -c 'import sys; sys.exit(0 if float(sys.argv[1])>0.02 else 1)' "$TD" && echo "OSK tr ok"

gwlr toplevel close app_id:org.gnome.TextEditor || true
sleep 1
cleanup_osk
EDITOR_PID=; OSK_PID=; trap - EXIT
