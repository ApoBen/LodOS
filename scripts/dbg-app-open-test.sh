#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# T667: opens EVERY app of the phosh app grid on the phone, one by one, and reports
# OK (alive + a window) / DIED / NOWINDOW per app. One script, no AI tokens: run it
# after any guest/rootfs/flatpak change.
#
# Usage: bash scripts/phone-app-open-test.sh [app-id ...]   (env: ANDROID_SERIAL)
# Needs: phone, the desktop session already running (phoc+phosh), guest rootfs.
# Output: orch/logs/app-open-<date>.txt, stdout ends with APP_OPEN=<ok>/<total>
set -uo pipefail
export LC_ALL=C
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT" || exit 1
source orch/env.sh

ADB=(adb); [[ -n "${ANDROID_SERIAL:-}" ]] && ADB+=(-s "$ANDROID_SERIAL")
PKG=org.lodos.app
WAIT_S=${WAIT_S:-15}
DATE=$(date +%Y%m%d-%H%M)
LOG="orch/logs/app-open-$DATE.txt"
mkdir -p orch/logs

# --------------------------------------------------------------- guest exec ---
# Runs a shell payload as the guest user lodos inside the running session
# (tawcroot: same uid/gid as the phosh session, so the flatpak bwrap shim works).
pkgdump=$("${ADB[@]}" shell "dumpsys package $PKG" | tr -d '\r')
nlib=$(sed -n 's/.*legacyNativeLibraryDir=//p' <<<"$pkgdump" | head -1)
if [[ -z "$nlib" ]]; then code=$(sed -n 's/.*codePath=//p' <<<"$pkgdump" | head -1); nlib="$code/lib"; fi
nlib="$nlib/arm64"
base=/data/user/0/$PKG
rfs=$base/files/rootfs
shm=$base/files/shm
run=$base/files/run
display=$base/files/display
gpu=$base/files/gpu/panvk
tawcroot="$nlib/libtawcroot.so"

# Same binds the session itself uses (GuestLaunch.buildArgv), so the apps see the
# same GPU driver, display dir and sockets as the ones phosh launches.
guest() {
  local b64
  b64=$(printf '%s' "$1" | base64 -w0)
  timeout 120 "${ADB[@]}" shell "run-as $PKG sh -c \"exec $tawcroot -i 1000:1000 -r $rfs -b /dev:/dev -b $shm:/dev/shm -b /proc:/proc -b /sys:/sys -b $run:/run/lodos -b $display:/run/lodos-host -b $gpu:/opt/lodos-gpu/panvk -- /usr/bin/env -i HOME=/home/lodos USER=lodos LOGNAME=lodos HOSTNAME=lodos PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin TERM=xterm-256color LANG=C.UTF-8 XDG_RUNTIME_DIR=/run/lodos WAYLAND_DISPLAY=wayland-0 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/lodos/session_bus DBUS_SYSTEM_BUS_ADDRESS=unix:path=/run/lodos/sysbus-private FLATPAK_BWRAP=/usr/local/bin/lodos-bwrap SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt XDG_DATA_DIRS=/home/lodos/.local/share/flatpak/exports/share:/var/lib/flatpak/exports/share:/usr/local/share:/usr/share /bin/bash -c 'echo $b64 | base64 -d | /bin/bash'\"" < /dev/null 2>&1 | tr -d '\r'
}

# ------------------------------------------------- session / desktop ready ---
PS_OUT=$("${ADB[@]}" shell 'ps -A -o NAME' | tr -d '\r')
if ! grep -qE '(^|/)phosh([[:space:]]|$)' <<<"$PS_OUT"; then
  echo "no phosh session on the phone: start the LodOS desktop first" >&2
  echo "APP_OPEN=0/0"
  exit 1
fi
if ! "${ADB[@]}" shell "run-as $PKG test -S files/run/bwrap-spawner.sock" >/dev/null 2>&1; then
  echo "no bwrap-spawner.sock: flatpak apps cannot start" >&2
  echo "APP_OPEN=0/0"
  exit 1
fi

# ------------------------------------------------------- enumerate the grid ---
# Every .desktop the phosh grid can show: the native apt ones + the flatpak
# exports, minus the ones the grid hides (XDG desktop-entry spec rules).
DESKS=$(guest '
for d in /usr/share/applications /usr/local/share/applications \
         /home/lodos/.local/share/flatpak/exports/share/applications \
         /var/lib/flatpak/exports/share/applications; do
  [ -d "$d" ] || continue
  for f in "$d"/*.desktop; do
    [ -f "$f" ] || continue
    grep -qi "^NoDisplay=true" "$f" && continue
    grep -qi "^Hidden=true" "$f" && continue
    grep -qi "^Type=Application" "$f" || continue
    te=$(sed -n "s/^TryExec=//p" "$f" | head -1)
    if [ -n "$te" ]; then
      case "$te" in /*) [ -x "$te" ] || continue;; *) command -v "$te" >/dev/null 2>&1 || continue;; esac
    fi
    # the session runs with XDG_CURRENT_DESKTOP=Phosh:GNOME
    cur=Phosh:GNOME
    osi=$(sed -n "s/^OnlyShowIn=//p" "$f" | head -1)
    if [ -n "$osi" ]; then
      show=0
      for x in $(echo "$osi" | tr ";" " "); do
        case ":$cur:" in *":$x:"*) show=1;; esac
      done
      [ $show -eq 1 ] || continue
    fi
    nsi=$(sed -n "s/^NotShowIn=//p" "$f" | head -1)
    if [ -n "$nsi" ]; then
      hide=0
      for x in $(echo "$nsi" | tr ";" " "); do
        case ":$cur:" in *":$x:"*) hide=1;; esac
      done
      [ $hide -eq 0 ] || continue
    fi
    id=$(basename "$f")
    name=$(sed -n "s/^Name=//p" "$f" | head -1)
    exec=$(sed -n "s/^Exec=//p" "$f" | head -1)
    term=$(sed -n "s/^Terminal=//p" "$f" | head -1)
    printf "%s\t%s\t%s\t%s\n" "$id" "$name" "$exec" "$term"
  done
done
' | sed '/^[[:space:]]*$/d' | sort -u)
if [[ -z "$DESKS" ]]; then
  echo "no .desktop entries found in the guest" >&2
  echo "APP_OPEN=0/0"
  exit 1
fi

# --------------------------------------------------------------- run one app ---
# Launch it the way the grid does: the desktop Exec= line (field codes removed)
# with the phosh session env. Wait $WAIT_S, then judge: process alive + a window
# was mapped. Window proof: a wayland client creates an xdg_toplevel (WAYLAND_DEBUG
# prints xdg_surface.get_toplevel). X11 apps are not judged (xwininfo hung the test).
run_app() {
  local id=$1 name=$2 execline=$3 term=$4
  local tag out alive=0 win=0 err=0 errlines b64
  tag=$(printf '%s' "$id" | tr -c 'a-zA-Z0-9._-' '_')
  # desktop entry field codes (%F %U %f %u ...) are placeholders, not arguments
  execline=$(sed -E 's/%[fFuUdDnNivckm]//g' <<<"$execline")
  # a terminal app opens inside the session terminal, like the grid does
  [[ "$term" == "true" ]] && execline="x-terminal-emulator -e $(printf '%q' "$execline")"
  b64=$(printf '%s\n' "$execline" | base64 -w0)
  out=$(guest "
set -u
d=/tmp/lodos-appopen
mkdir -p \$d
tag=$tag
log=\$d/\$tag.log
fifo=\$d/\$tag.fifo
pidf=\$d/\$tag.pid
rm -f \"\$log\" \"\$fifo\" \"\$pidf\"
mkfifo \"\$fifo\"
printf '%s' '$b64' | base64 -d > \$d/\$tag.exec
{ echo \"echo \$\$ > \$d/\$tag.pid\"; cat \$d/\$tag.exec; } > \$d/\$tag.sh
# the session env (the grid inherits it from phosh)
pid=\$(pgrep -x phosh | head -1)
E=()
if [ -n \"\$pid\" ]; then
  while IFS= read -r l; do [ -n \"\$l\" ] && E+=(\"\$l\"); done < <(tr '\\0' '\\n' < /proc/\$pid/environ)
fi
xd=':0'
for l in \"\${E[@]}\"; do case \"\$l\" in DISPLAY=*) xd=\"\${l#DISPLAY=}\";; esac; done
cd /home/lodos 2>/dev/null || cd /
setsid env -i \"\${E[@]:-HOME=/home/lodos}\" WAYLAND_DEBUG=1 bash \$d/\$tag.sh > \"\$fifo\" 2>&1 < /dev/null &
# keep the app stderr, drop the huge wayland debug dump
( awk '!/^\\[[0-9]+\\.[0-9]+\\]/ || /get_toplevel|xdg_toplevel/ { print; fflush() }' < \"\$fifo\" > \"\$log\" ) < /dev/null 2>/dev/null &
sleep $WAIT_S
echo A1 >> \$d/$tag.trace
alive=0
if [ -s \$pidf ] && kill -0 \$(cat \$pidf) 2>/dev/null; then alive=1; fi
echo A2 >> \$d/$tag.trace
win=0
grep -q 'get_toplevel' \$log 2>/dev/null && win=1
echo A4 >> \$d/$tag.trace
err=0
grep -qiE 'failed to open display|cannot open display|unable to initialize|could not|cannot connect|no protocol|not found|No such file' \$log 2>/dev/null && err=1
echo A5 >> \$d/$tag.trace
echo ALIVE=\$alive WINDOW=\$win ERR=\$err
echo '--- stderr ---'
tail -8 \$log 2>/dev/null
# close the app tree we started
if [ -s \$pidf ]; then
  p=\$(cat \$pidf)
  kill -TERM -\$p 2>/dev/null || kill -TERM \$p 2>/dev/null || true
  sleep 1
  kill -KILL -\$p 2>/dev/null || true
  rm -f \$pidf
fi
# a flatpak app runs in a host-side sandbox (bwrap spawner) and outlives the launcher
case \"$execline\" in *flatpak*) pkill -f '/app/bin/' 2>/dev/null || true;; esac
sleep 1
rm -f \$fifo
" 2>&1)
  grep -q '^ALIVE=1' <<<"$out" && alive=1
  grep -q '^WINDOW=1' <<<"$out" && win=1
  grep -q '^ERR=1' <<<"$out" && err=1
  errlines=$(sed -n '/^--- stderr ---$/,$p' <<<"$out" | tail -n +2 | grep -v '^[[:space:]]*$' | head -6)
  if [[ $alive -eq 1 && $win -eq 1 ]]; then
    echo "OK $id"
  elif [[ $alive -eq 1 ]]; then
    echo "NOWINDOW $id"
  else
    echo "DIED $id"
  fi
  {
    echo "### $id ($name)  exec=$execline"
    echo "### result: alive=$alive window=$win err=$err"
    [[ -n "$errlines" ]] && echo "$errlines"
    echo
  } >>"$LOG"
}

# ------------------------------------------------------------------- main ----
{
  echo "# T667 app-open test $DATE"
  echo "# desktop entries: $(wc -l <<<"$DESKS")"
  printf '%s\n' "$DESKS" | sed 's/^/# /'
} >"$LOG"

OK=0; TOTAL=0
while IFS=$'\t' read -r id name execline term; do
  [[ -n "$id" ]] || continue
  if [[ $# -gt 0 ]]; then
    want=0
    for a in "$@"; do [[ "$a" == "$id" || "$a" == "${id%.desktop}" ]] && want=1; done
    [[ $want -eq 1 ]] || continue
  fi
  TOTAL=$((TOTAL+1))
  res=$(run_app "$id" "$name" "$execline" "$term")
  echo "$res"
  echo "$res" >>"$LOG"
  [[ "$res" == OK* ]] && OK=$((OK+1))
done <<<"$DESKS"

{
  echo
  echo "APP_OPEN=$OK/$TOTAL"
} >>"$LOG"
echo "log: $LOG"
echo "APP_OPEN=$OK/$TOTAL"
