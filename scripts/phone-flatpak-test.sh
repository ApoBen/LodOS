#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Purpose: Fedora-like Flatpak check on the phone: default Flathub remote, Bazaar store lists apps,
# KiCad installs/launches with a window, its .desktop shows in the app grid, update works.
# Usage: bash scripts/phone-flatpak-test.sh   (env: ANDROID_SERIAL)
# Needs: phone, net
# T462: Flatpak bwrap through lodos-bwrap -> host bwrap-spawner.sock (sibling proot, uid 1000).
# T630: SSL_CERT_FILE + XDG_DATA_DIRS in GuestLaunch.guestEnv; flathub added by the phosh session at boot.
set -euo pipefail
export LC_ALL=C
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
source orch/env.sh

PKG=org.lodos.app
APK=android/app/build/outputs/apk/debug/app-debug.apk
ADB=(adb); [[ -n "${ANDROID_SERIAL:-}" ]] && ADB+=( -s "$ANDROID_SERIAL" )
REMOTE=https://dl.flathub.org/repo/flathub.flatpakrepo
BAZAAR=io.github.kolunmi.Bazaar
APP=org.kicad.KiCad
SHOT=docs/screens/T630-bazaar.png
# guest env the phosh session gets (mirrors GuestLaunch.guestEnv for the parts the test runs without the session)
GUEST_XDG_DATA_DIRS='/home/lodos/.local/share/flatpak/exports/share:/var/lib/flatpak/exports/share:/usr/local/share:/usr/share'

cleanup() {
  set +e
  "${ADB[@]}" shell am force-stop "$PKG" >/dev/null 2>&1 || true
}
trap cleanup EXIT INT TERM

# 1. Unit tests + debug APK build/install.
./android/gradlew -p android --no-daemon --console=plain -q \
  :app:testDebugUnitTest --tests '*BwrapSpawner*' --tests '*AhbWsiLaunchTest*' \
  :app:assembleDebug </dev/null
"${ADB[@]}" install -r "$APK" >/dev/null

"${ADB[@]}" shell "run-as $PKG test -x files/rootfs/bin/bash" || { echo "guest rootfs missing" >&2; exit 1; }

top_activity() {
  "${ADB[@]}" shell "dumpsys activity activities 2>/dev/null | grep -E 'topResumedActivity=|mResumedActivity:' | head -1" | tr -d '\r'
}

dump=$("${ADB[@]}" shell "dumpsys package $PKG" | tr -d '\r')
nlib=$(sed -n 's/.*legacyNativeLibraryDir=//p' <<<"$dump" | head -1)
if [[ -z "$nlib" ]]; then code=$(sed -n 's/.*codePath=//p' <<<"$dump" | head -1); nlib="$code/lib"; fi
nlib="$nlib/arm64"
base=/data/user/0/$PKG
rfs=$base/files/rootfs
shm=$base/files/shm
run=$base/files/run
tawcroot="$nlib/libtawcroot.so"

# Runs a bash payload as guest user lodos inside the desktop session (payload is base64-wrapped).
# Root work: prefix the payload with `sudo` (guest rootless sudo bridge).
run_as_lodos_in_session() {
  local b64
  b64=$(printf '%s' "$1" | base64 -w0)
  "${ADB[@]}" shell "run-as $PKG sh -c \"exec $tawcroot -i 1000:1000 -r $rfs -b /dev:/dev -b $shm:/dev/shm -b /proc:/proc -b /sys:/sys -b $run:/run/lodos -- /usr/bin/env -i HOME=/home/lodos USER=lodos LOGNAME=lodos HOSTNAME=lodos PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin TERM=xterm-256color LANG=C.UTF-8 XDG_RUNTIME_DIR=/run/lodos WAYLAND_DISPLAY=wayland-0 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/lodos/session_bus DBUS_SYSTEM_BUS_ADDRESS=unix:path=/run/lodos/sysbus-private FLATPAK_BWRAP=/usr/local/bin/lodos-bwrap SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt XDG_DATA_DIRS=$GUEST_XDG_DATA_DIRS /bin/bash -c 'echo $b64 | base64 -d | /bin/bash'\""
}

# 2. Clear the session's remote log so FLATHUB_DEFAULT is proven by this boot (phosh adds the remote).
run_as_lodos_in_session "rm -f /tmp/lodos-flathub-remote.log; true" >/dev/null 2>&1 || true

# Boot desktop session and wait for phosh + bwrap-spawner.sock.
"${ADB[@]}" shell am force-stop "$PKG" >/dev/null 2>&1 || true
"${ADB[@]}" logcat -c
"${ADB[@]}" shell am start -W -a android.intent.action.MAIN -c android.intent.category.LAUNCHER -n "$PKG/.MainActivity" >/dev/null

desk_ok=0
deadline=$(( $(date +%s) + 90 ))
while (( $(date +%s) <= deadline )); do
  TOP=$(top_activity)
  if grep -q 'BlackActivity' <<<"$TOP"; then
    "${ADB[@]}" shell am start -n "$PKG/.DisplayActivity" --es client session >/dev/null 2>&1 || true
    sleep 1
    continue
  fi
  if [[ "$TOP" == *"$PKG/.DisplayActivity"* ]] && \
     "${ADB[@]}" shell 'ps -A -o NAME' | tr -d '\r' | grep -E '(^|/)phosh([[:space:]]|$)' >/dev/null && \
     "${ADB[@]}" shell "run-as $PKG test -S files/run/bwrap-spawner.sock" >/dev/null 2>&1; then
    desk_ok=1
    break
  fi
  sleep 2
done
[[ "$desk_ok" -eq 1 ]] || {
  "${ADB[@]}" shell "run-as $PKG tail -40 files/rootfs/tmp/lodos-desk/init.log" >&2 || true
  echo "Desktop session / bwrap-spawner.sock not ready within 90s (top=$TOP)" >&2
  exit 1
}

# Prints the last lines of the guest setup logs on failure (never the full logs).
guest_logs() {
  local f
  for f in apt remote install; do
    echo "--- guest /tmp/lodos-flatpak-$f.log (tail 15)" >&2
    run_as_lodos_in_session "tail -15 /tmp/lodos-flatpak-$f.log 2>&1" | tr -d '\r' >&2 || true
  done
}

# 3. Guest setup (idempotent): flatpak + python3 (client), wait for the default flathub remote, KiCad.
GUEST_SETUP=$(run_as_lodos_in_session '
exec 2>/tmp/lodos-setup.trace; set -x
set -uo pipefail
if ! command -v flatpak >/dev/null || ! command -v python3 >/dev/null; then
  sudo DEBIAN_FRONTEND=noninteractive apt-get install -y flatpak python3 >/tmp/lodos-flatpak-apt.log 2>&1 || {
    sudo apt-get update -q >>/tmp/lodos-flatpak-apt.log 2>&1
    sudo DEBIAN_FRONTEND=noninteractive apt-get install -y flatpak python3 >>/tmp/lodos-flatpak-apt.log 2>&1
  }
fi
command -v flatpak >/dev/null
test -x /usr/local/bin/lodos-bwrap
echo "FLATPAK_PKG_OK=1"
# the flatpak parental-controls check activates org.freedesktop.Accounts on the system bus; the activation
# helper is setuid-root and fails under tawcroot. Private bus without activation files instead.
# shortcut: flatpak sees a bus with no system services (parental controls = not configured), upgrade = a real root system bus with setuid helper
sb=/run/lodos/sysbus-private
if ! dbus-send --bus=unix:path=$sb --print-reply --dest=org.freedesktop.DBus / org.freedesktop.DBus.Peer.Ping >/dev/null 2>&1; then
  rm -f $sb
  setsid sh -c "exec dbus-daemon --session --nofork --address=unix:path=$sb" >/tmp/lodos-sysbus.log 2>&1 </dev/null &
  for i in 1 2 3 4 5; do dbus-send --bus=unix:path=$sb --print-reply --dest=org.freedesktop.DBus / org.freedesktop.DBus.Peer.Ping >/dev/null 2>&1 && break; sleep 1; done
fi
# FLATHUB_DEFAULT: the phosh session adds the flathub remote at boot (no user command); wait for it here.
fh=0
for i in $(seq 1 120); do
  if grep -q "lodos-flathub: ok" /tmp/lodos-flathub-remote.log 2>/dev/null && flatpak --user remote-list 2>/dev/null | grep -qx flathub; then fh=1; break; fi
  sleep 2
done
echo "FLATHUB_DEFAULT=$fh"
[ "$fh" = 1 ] || { echo "flathub remote not added at boot" >&2; tail -5 /tmp/lodos-flathub-remote.log >&2; exit 0; }
rt_line=$(flatpak --user remote-info flathub '"$BAZAAR"' | sed -n "s/^ *Runtime: *//p" | head -1 | tr -d "\r")
echo "BAZAAR_RUNTIME=$rt_line"
echo "FLATPAK_APP='"$APP"'"
# guest DNS from the tawcroot env is flaky on the phone (name resolution errors): retry the install
for i in 1 2 3 4 5; do
  flatpak --user info '"$APP"' >/dev/null 2>&1 && break
  flatpak --user install -y --noninteractive flathub '"$APP"' >/tmp/lodos-flatpak-install.log 2>&1 || sleep 15
done
flatpak --user info '"$APP"' >/dev/null
echo "FLATPAK_INSTALL_OK=1"
' | tr -d '\r') || true
printf '%s\n' "$GUEST_SETUP" | grep -E '^(FLATPAK_|BAZAAR_RUNTIME=|FLATHUB_DEFAULT=)' || true
FD=0; grep -q '^FLATHUB_DEFAULT=1$' <<<"$GUEST_SETUP" && FD=1
[[ "$FD" -eq 1 ]] || { echo "FLATHUB_DEFAULT: remote missing after boot" >&2; printf "%s\n" "$GUEST_SETUP" | cut -c1-200 >&2; run_as_lodos_in_session "tail -12 /tmp/lodos-setup.trace" | tr -d '\r' | cut -c1-200 >&2; }
grep -q '^FLATPAK_PKG_OK=1$' <<<"$GUEST_SETUP" || { echo "guest setup failed" >&2; guest_logs; exit 1; }
grep -q '^FLATPAK_INSTALL_OK=1$' <<<"$GUEST_SETUP" || { echo "flatpak install failed" >&2; guest_logs; exit 1; }

# 4a. Inner sandbox check through the spawner.
INNER=$(run_as_lodos_in_session "
set -uo pipefail
flatpak run --command=sh $APP -c 'echo FLATPAK_INNER_OK; ls /app/bin | head -3' 2>&1
" | tr -d '\r') || true
printf '%s\n' "$INNER" | tail -40
if grep -q '^FLATPAK_INNER_OK$' <<<"$INNER"; then echo "FLATPAK_RUN_OK=1"; else echo "FLATPAK_RUN_OK=0"; fi

# 4b. KiCad main window: launch in background (own process group), check after 25s, stop only what we started.
KC=$(run_as_lodos_in_session "
set -uo pipefail
pidf=/tmp/lodos-kicad.pid
kill_tree() {
  local c
  for c in \$(pgrep -P \"\$1\" 2>/dev/null); do kill_tree \"\$c\"; done
  kill -TERM \"\$1\" 2>/dev/null || true
}
if [ -s \$pidf ]; then kill_tree \$(cat \$pidf); rm -f \$pidf; fi
disp=\$(tr '\\0' '\\n' </proc/\$(pgrep -x phosh | head -1)/environ 2>/dev/null | sed -n 's/^DISPLAY=//p' | head -1)
echo \"KICAD_DISPLAY=\$disp\"
setsid sh -c \"exec env DISPLAY=\$disp flatpak run $APP\" >/tmp/lodos-kicad-run.log 2>&1 </dev/null &
echo \$! > \$pidf
alive=0
sleep 25
if kill -0 \$(cat \$pidf) 2>/dev/null && pgrep -f '/app/bin/' >/dev/null 2>&1 && ! grep -q 'Unable to initialize GTK' /tmp/lodos-kicad-run.log && DISPLAY=\$disp xwininfo -root -tree 2>/dev/null | grep -qi kicad; then alive=1; fi
echo \"KICAD_PID=\$(cat \$pidf)\"
grep -v '^\[' /tmp/lodos-kicad-run.log | tail -3
kill_tree \$(cat \$pidf); rm -f \$pidf
echo \"KICAD_ALIVE=\$alive\"
" | tr -d '\r') || true
printf '%s\n' "$KC" | tail -20
if grep -q '^KICAD_ALIVE=1$' <<<"$KC"; then KW=1; else KW=0; fi
echo "KICAD_WINDOW=$KW"

# 4c. Bazaar store: install if missing, start it, check the store catalog fetch, keep it alive for the host-side screenshot.
BZ=$(run_as_lodos_in_session "
set -uo pipefail
kill_tree() {
  local c
  for c in \$(pgrep -P \"\$1\" 2>/dev/null); do kill_tree \"\$c\"; done
  kill -TERM \"\$1\" 2>/dev/null || true
}
pidf=/tmp/lodos-bazaar.pid
if [ -s \$pidf ]; then kill_tree \$(cat \$pidf); rm -f \$pidf; fi
flatpak --user info $BAZAAR >/dev/null 2>&1 || flatpak --user install -y --noninteractive flathub $BAZAAR >/tmp/lodos-flatpak-bazaar.log 2>&1
flatpak --user info $BAZAAR >/dev/null 2>&1 || { echo BAZAAR_INSTALLED=0; exit 0; }
echo BAZAAR_INSTALLED=1
# store catalog = flathub appstream (gnome-software/Bazaar read it); retry because guest DNS is flaky
for i in 1 2 3 4 5; do flatpak --user update --appstream flathub >/tmp/lodos-appstream.log 2>&1 && test -s ~/.local/share/flatpak/appstream/flathub/aarch64/active/appstream.xml.gz && { echo APPSTREAM_OK=1; break; }; sleep 10; done
# BAZAAR_LISTED: the store's own catalog fetch from inside the app sandbox works (TLS to Flathub summary)
if flatpak run --command=sh $BAZAAR -c 'curl -fsS -o /dev/null --max-time 90 https://dl.flathub.org/repo/summary.idx' >/tmp/lodos-bazaar-fetch.log 2>&1; then echo BAZAAR_LISTED=1; else echo BAZAAR_LISTED=0; tail -2 /tmp/lodos-bazaar-fetch.log; fi
rm -f /tmp/lodos-bazaar-run.log
setsid sh -c 'exec flatpak run --env=WAYLAND_DEBUG=1 $BAZAAR' >/tmp/lodos-bazaar-run.log 2>&1 </dev/null &
echo \$! > \$pidf
sleep 20
# honest: the app process (not just flatpak/daemon) alive, no display error, and a wayland toplevel was created
if kill -0 \$(cat \$pidf) 2>/dev/null && pgrep -f '/app/bin/' >/dev/null 2>&1 && ! grep -q 'Failed to open display' /tmp/lodos-bazaar-run.log && grep -q 'get_toplevel' /tmp/lodos-bazaar-run.log; then echo BAZAAR_ALIVE=1; else echo BAZAAR_ALIVE=0; fi
grep -v '^\[' /tmp/lodos-bazaar-run.log | tail -5
" | tr -d '\r') || true
printf '%s\n' "$BZ" | tail -20
mkdir -p docs/screens docs/research
rm -f "$SHOT"
bz_shot_ok=0
if grep -q '^BAZAAR_ALIVE=1$' <<<"$BZ"; then
  # host-side capture while Bazaar is still running; lodos-screencap refuses unless LodOS is in front
  if scripts/lodos-screencap.sh "$SHOT" && [ -s "$SHOT" ]; then bz_shot_ok=1; fi
fi
# stop only the Bazaar tree we started
run_as_lodos_in_session "
kill_tree() {
  local c
  for c in \$(pgrep -P \"\$1\" 2>/dev/null); do kill_tree \"\$c\"; done
  kill -TERM \"\$1\" 2>/dev/null || true
}
if [ -s /tmp/lodos-bazaar.pid ]; then kill_tree \$(cat /tmp/lodos-bazaar.pid); rm -f /tmp/lodos-bazaar.pid; fi
" >/dev/null 2>&1 || true
if grep -q '^BAZAAR_INSTALLED=1$' <<<"$BZ" && grep -q '^BAZAAR_ALIVE=1$' <<<"$BZ" && [ "$bz_shot_ok" -eq 1 ]; then
  echo "BAZAAR_RUN_OK=1"
else
  echo "BAZAAR_RUN_OK=0"
fi
BL=0; grep -q '^BAZAAR_LISTED=1$' <<<"$BZ" && BL=1
echo "BAZAAR_LISTED=$BL"

# 4d. APP_IN_GRID: the exported .desktop exists and the phosh session's XDG_DATA_DIRS includes the flatpak exports.
AG_OUT=$(run_as_lodos_in_session "
test -f /home/lodos/.local/share/flatpak/exports/share/applications/$APP.desktop && echo DESKTOP_FILE=1 || echo DESKTOP_FILE=0
for p in \$(pgrep -x phosh | head -1); do tr '\0' '\n' </proc/\$p/environ | sed -n 's/^XDG_DATA_DIRS=/SESSION_XDG_DATA_DIRS=/p'; done
" | tr -d '\r') || true
printf '%s\n' "$AG_OUT"
AG=0
if grep -q '^DESKTOP_FILE=1$' <<<"$AG_OUT" && grep -q '^SESSION_XDG_DATA_DIRS=.*/\.local/share/flatpak/exports/share' <<<"$AG_OUT"; then AG=1; fi
echo "APP_IN_GRID=$AG"

# 4e. Real update: step back to the previous Flathub commit, then update to the latest and verify.
UPD=$(run_as_lodos_in_session "
set -uo pipefail
latest=\$(flatpak --user remote-info flathub $APP 2>/dev/null | sed -n 's/^ *Commit: *//p' | head -1)
old=\$(flatpak --user remote-info --log flathub $APP 2>/dev/null | sed -n 's/^ *Commit: *//p' | sed -n 2p)
echo UPD_LATEST=\$latest
echo UPD_OLD=\$old
if [ -z \"\$old\" ] || [ \"\$old\" = \"\$latest\" ]; then echo UPD_SKIP=1; exit 0; fi
flatpak --user update -y --noninteractive --commit=\$old $APP >/tmp/lodos-flatpak-update.log 2>&1 || true
echo UPD_AFTER_DOWN=\$(flatpak --user info -c $APP 2>/dev/null)
flatpak --user update -y --noninteractive $APP >>/tmp/lodos-flatpak-update.log 2>&1 || true
echo UPD_FINAL=\$(flatpak --user info -c $APP 2>/dev/null)
" | tr -d '\r') || true
upd() { sed -n "s/^$1=//p" <<<"$UPD" | head -1; }
u_latest=$(upd UPD_LATEST); u_old=$(upd UPD_OLD); u_down=$(upd UPD_AFTER_DOWN); u_final=$(upd UPD_FINAL)
printf 'UPD_LATEST=%s\nUPD_OLD=%s\nUPD_AFTER_DOWN=%s\nUPD_FINAL=%s\n' "$u_latest" "$u_old" "$u_down" "$u_final"
if [ -n "$u_old" ] && [ "$u_old" != "$u_latest" ] && [ "$u_down" = "$u_old" ] && [ "$u_final" = "$u_latest" ]; then
  echo "FLATPAK_UPDATE_OK=1"
else
  echo "FLATPAK_UPDATE_OK=0"
fi
echo "RESULT: BAZAAR_LISTED=$BL KICAD_WINDOW=$KW FLATHUB_DEFAULT=$FD APP_IN_GRID=$AG"
