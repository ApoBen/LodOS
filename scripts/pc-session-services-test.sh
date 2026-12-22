#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Purpose: run scripts/guest/lodos-session-services in the PC guest under tawcroot (the phone's runner) and check
#   sound, secret storage, desktop portal and autostart. Isolated from the host desktop (own runtime dir and buses).
# Usage: bash scripts/pc-session-services-test.sh
# Needs: pc; build/pc-rootfs with pulseaudio-utils sox weston xdg-desktop-portal-gtk gnome-keyring libsecret-tools;
#   build/tawcroot/x86_64/tawcroot (ARCH=x86_64 scripts/build-tawcroot.sh)
# Output: <name> OK|FAIL <detail>; last line SESSION_SERVICES PASS|FAIL
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"; cd "$ROOT"
source orch/env.sh
RFS=$ROOT/build/pc-rootfs
TAWC=$ROOT/build/tawcroot/x86_64/tawcroot
W=$(mktemp -d "${TMPDIR:-/tmp}/lodos-sst.XXXXXX")
mkdir -p "$W"/{run/pulse,shm,home/.config/autostart,share}; chmod 700 "$W/run"
(cd native/lodos-audio && cargo build --release -q)
[ -x build/audio-relay/x86_64/lodos-audio-relay ] || bash scripts/build-audio-relay.sh >/dev/null
cp scripts/guest/{lodos-session-services,audio-start.sh,pulse-lodos.pa} "$W/share/"

# As SessionServices.kt writes them: secrets and portals start on demand (Android limits an app's child processes).
cp -r "$RFS/usr/share/dbus-1/services" "$W/services"
for x in org.freedesktop.portal.Desktop=portals org.freedesktop.impl.portal.desktop.gtk=backend org.freedesktop.secrets=keyring org.freedesktop.impl.portal.Secret=keyring; do
  printf '[D-BUS Service]\nName=%s\nExec=/bin/bash /tmp/lodos-sst/lodos-session-services %s\n' "${x%=*}" "${x#*=}" > "$W/services/${x%=*}.service"
done

LODOS_AUDIO_SOCK=$W/run/audio.sock LODOS_AUDIO_BACKEND=wav LODOS_AUDIO_WAV=$W/out.wav LODOS_AUDIO_WAV_TRIM=1 \
  native/lodos-audio/target/release/lodos-audio 2>"$W/audio.log" &
HOST_AUDIO=$!
LODOS_AUDIO_MODE=mic LODOS_AUDIO_ALLOW=1 LODOS_AUDIO_FIFO=$W/run/pulse/mic.fifo native/lodos-audio/target/release/lodos-audio 2>"$W/mic.log" &
HOST_MIC=$!
GUEST=
cleanup() {
  # tawcroot does not kill its guest tree: signal exactly the processes that carry this run's marker.
  for e in /proc/[0-9]*/environ; do
    if grep -qzxF "LODOS_SST=$W" "$e" 2>/dev/null; then p=${e#/proc/}; kill -9 "${p%/environ}" 2>/dev/null || true; fi
  done
  kill "$HOST_AUDIO" "$HOST_MIC" 2>/dev/null || true
  rm -rf "$W"
}
trap cleanup EXIT

cat > "$W/share/check.sh" <<'EOF'
cd "$HOME"
ok() { echo "$1 OK ${2:-}"; }; bad() { echo "$1 FAIL ${2:-}"; }
ms() { echo $(( ($(date +%s%N) - T0) / 1000000 )); }
weston --backend=headless --socket=wl-t --idle-time=0 >weston.log 2>&1 &
dbus-daemon --session --address="$DBUS_SYSTEM_BUS_ADDRESS" --nofork --nopidfile >sys.log 2>&1 &
dbus-daemon --session --address="$DBUS_SESSION_BUS_ADDRESS" --nofork --nopidfile >bus.log 2>&1 &
for _ in $(seq 80); do [ -S "$XDG_RUNTIME_DIR/wl-t" ] && [ -S "$XDG_RUNTIME_DIR/bus" ] && [ -S "$XDG_RUNTIME_DIR/sys" ] && break; sleep .1; done
dbus-update-activation-environment --all
printf '[Desktop Entry]\nType=Application\nExec=/bin/sh -c "echo 100%%%% >> $HOME/auto; exec sleep 60" %%u\n' > .config/autostart/a.desktop
printf '[Desktop Entry]\nHidden=true\nExec=/usr/bin/touch %s/hidden\n' "$HOME" > .config/autostart/b.desktop
gsettings set org.gnome.desktop.interface color-scheme prefer-dark
/bin/bash /tmp/lodos-sst/lodos-session-services; sleep 4
names=$(busctl --user --no-legend --acquired list | awk '{print $1}')
grep -qE 'portal|secrets|keyring' <<<"$names" && bad idle-helpers "$(tr '\n' ' ' <<<"$names")" || ok idle-helpers "none running"
T0=$(date +%s%N)
scheme() { timeout 10 gdbus call --session --dest org.freedesktop.portal.Desktop --object-path /org/freedesktop/portal/desktop \
  --method org.freedesktop.portal.Settings.ReadOne org.freedesktop.appearance color-scheme 2>&1; }
r=$(scheme); t=$(ms); [ "$t" -lt 5000 ] && ok portal-start "${t}ms" || bad portal-start "${t}ms"
case "$r" in *"uint32 1"*) ok portal-dark;; *) bad portal-dark "$r";; esac
gsettings set org.gnome.desktop.interface color-scheme default; sleep .5
r=$(scheme); case "$r" in *"uint32 0"*) ok portal-light;; *) bad portal-light "$r";; esac
i=$(timeout 10 gdbus introspect --session --dest org.freedesktop.portal.Desktop --object-path /org/freedesktop/portal/desktop)
case "$i" in *portal.FileChooser*) ok portal-filechooser;; *) bad portal-filechooser;; esac
r=$(printf s3cret | timeout 10 secret-tool store --label=t app sst 2>&1; timeout 10 secret-tool lookup app sst 2>&1)
[ "$r" = s3cret ] && ok keyring || bad keyring "$r"
for _ in $(seq 50); do [ -S "$XDG_RUNTIME_DIR/pulse/native.sock" ] && break; sleep .1; done
sox -q -n -r 48000 -c 2 -b 16 t.wav synth 2 sine 440 vol 0.5
r=$(timeout 15 paplay t.wav 2>&1) && ok paplay || bad paplay "$r"
grep -q recording=true /tmp/lodos-sst-run/mic.log && bad mic-idle "opened before anyone recorded" || ok mic-idle
timeout 3 parec --raw --format=s16le --rate=48000 --channels=1 >rec.raw 2>/dev/null
r=$(python3 -I -c 'import array,sys; a=array.array("h",open("rec.raw","rb").read()); print(len(a), max(a or [0]))')
set -- $r; [ "$1" -gt 90000 ] && [ "$1" -lt 160000 ] && [ "$2" -gt 7000 ] && ok mic-record "samples=$1 peak=$2" || bad mic-record "samples=$1 peak=$2"
sleep 2; [ "$(grep -c '\[mic\] close' /tmp/lodos-sst-run/mic.log)" = 1 ] && ok mic-closed || bad mic-closed "$(tr '\n' ' ' </tmp/lodos-sst-run/mic.log)"
LODOS_SERVICES_LOG=$HOME/again.log /bin/bash /tmp/lodos-sst/lodos-session-services; sleep 1
grep -qE '^start (audio|autostart-a)$' again.log && bad single-instance "$(tr '\n' ' ' <again.log)" || ok single-instance
[ "$(cat auto 2>/dev/null)" = "100%" ] && [ ! -e hidden ] && ok autostart || bad autostart "$(cat auto 2>&1)"
[ -n "${LODOS_SST_VERBOSE:-}" ] && { cat services.log bus.log; }
echo guest-done
EOF

env -i LODOS_SST="$W" LODOS_SST_VERBOSE="${LODOS_SST_VERBOSE:-}" HOME=/tmp/lodos-sst-home USER=lodos LANG=C.UTF-8 TERM=xterm \
  PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin XDG_RUNTIME_DIR=/run/lodos \
  XDG_CURRENT_DESKTOP=Phosh:GNOME GTK_A11Y=none NO_AT_BRIDGE=1 GIO_USE_VFS=local GDK_DEBUG=no-portals GTK_USE_PORTAL=0 \
  WAYLAND_DISPLAY=wl-t DBUS_SESSION_BUS_ADDRESS=unix:path=/run/lodos/bus DBUS_SYSTEM_BUS_ADDRESS=unix:path=/run/lodos/sys \
  PULSE_SERVER=unix:/run/lodos/pulse/native.sock LODOS_AUDIO_RELAY=/tmp/lodos-sst-relay/lodos-audio-relay \
  LODOS_AUDIO_START=/tmp/lodos-sst/audio-start.sh LODOS_PULSE_CONFIG=/tmp/lodos-sst/pulse-lodos.pa \
  LODOS_SERVICES_LOG=/tmp/lodos-sst-home/services.log \
  "$TAWC" -i 1000:1000 -r "$RFS" -b /dev:/dev -b "$W/shm:/dev/shm" -b /proc:/proc -b /sys:/sys -b "$W/run:/run/lodos" \
  -b "$W:/tmp/lodos-sst-run" -b "$W/services:/usr/share/dbus-1/services" -b "$W/share:/tmp/lodos-sst" -b "$W/home:/tmp/lodos-sst-home" -b "$ROOT/build/audio-relay/x86_64:/tmp/lodos-sst-relay" \
  -- /bin/bash /tmp/lodos-sst/check.sh >"$W/guest.log" 2>&1 &
GUEST=$!
for _ in $(seq 100); do grep -q '^guest-done' "$W/guest.log" 2>/dev/null && break; kill -0 "$GUEST" 2>/dev/null || break; sleep .5; done
cat "$W/guest.log"
kill "$HOST_AUDIO" 2>/dev/null; wait "$HOST_AUDIO" 2>/dev/null || true
n=$(stat -c %s "$W/out.wav" 2>/dev/null || echo 0)
if [ "$n" -gt 192000 ]; then a="audio-to-host OK bytes=$n"; else a="audio-to-host FAIL bytes=$n $(tail -2 "$W/audio.log")"; fi
echo "$a"
if grep -q '^guest-done' "$W/guest.log" && ! grep -q ' FAIL' "$W/guest.log" && [[ $a == *" OK "* ]]; then echo "SESSION_SERVICES PASS"
else echo "SESSION_SERVICES FAIL"; exit 1; fi
