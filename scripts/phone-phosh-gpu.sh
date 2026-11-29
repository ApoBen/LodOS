#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# T202: phosh (session shell, lockscreen first) on phone guest with zink over PanVK ICD
# (glibc aarch64 Debian trixie proot, /dev/mali0 bound), nested in a headless aarch64
# lodos-wl on the phone. Same host/guest transport and renderer setup as scripts/phone-phosh-session.sh:
# wlroots with LODOS_WLR_NODRM=1, WLR_RENDERER=gles2, libunix2abstract LD_PRELOAD, abstract socket.
# Session: guest session dbus (abstract socket, custom config) + phoc -E /usr/libexec/phosh.
# GSETTINGS_BACKEND=memory (R59). No software fallback (D22): a non-zink renderer fails the run.
# Prints PHOC_GL_RENDERER=<string>, PHOSH_ALIVE=1|0 and PNG_STDDEV=<value>. Uses ANDROID_SERIAL only.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"
source orch/env.sh

ADB=(adb -s "$ANDROID_SERIAL")
L=/data/local/tmp/lodos/t202
PROOT_DIR=$L/proot
RFS=$L/rootfs/debian
TB=build/rootfs/debian-trixie-arm64-phone.tar.gz

# Phone phosh GPU script variables (PHONE only, never TABLET_SERIAL).
W=${PHONE_PHOC_W:-720}; H=${PHONE_PHOC_H:-1600}
HOST=/data/local/tmp/lodos/t202
RUN=$HOST/run
DUMP=$RUN/T202.ppm
GT=/tmp/lodos-t202
GTH=$RFS/tmp/lodos-t202
GUEST_PANVK=/opt/lodos-gpu/panvk
ICD_NAME=panfrost_icd.aarch64.json
ICD_GUEST=$GUEST_PANVK/$ICD_NAME
OUT=build/phone-phosh-gpu
PNG=docs/screens/T202-phone-phosh-gpu.png
GLOG_HOST=$OUT/phoc.log
WLOG_HOST=$OUT/lodos-wl.log
SECS_SETTLE=${PHONE_PHOSH_WAIT:-20}
mkdir -p "$OUT" docs/screens
rm -f "$GLOG_HOST" "$WLOG_HOST"

[ -n "${ANDROID_SERIAL:-}" ] || { echo "ANDROID_SERIAL is required" >&2; exit 1; }
[ -f build/rs/arm64/lodos-wl ] || { echo 'build/rs/arm64/lodos-wl missing: bash scripts/build-rs.sh native/lodos-wl --features headless' >&2; exit 1; }
[ -s build/u2a/libunix2abstract.so ] || { echo 'build/u2a/libunix2abstract.so missing (T043 build step)' >&2; exit 1; }

PID_WL=
GPID=
CTLPC=$PWD/$OUT/ctl.sock
CTLABS=lodos-t202-ctl
write_doc() { # $1 = status line, optional $2 = extra block
  local tmp; tmp=$(mktemp)
  awk '/^## phosh GPU \(T202\)$/{skip=1; next} /^## /{skip=0} !skip' "$DOC" > "$tmp"
  {
    echo
    echo '## phosh GPU (T202)'
    echo
    echo 'Phone guest: Debian trixie arm64 proot. phosh 0.46 (trixie) as the phoc `-E` session shell, phoc gles2 against the same wlroots 0.18.2 in `/opt/wlr-lodos` (LODOS_WLR_NODRM=1, WLR_RENDERER=gles2), Mesa zink over the PanVK ICD (`VK_ICD_FILENAMES` = `'"$ICD_GUEST"'`, `/dev/mali0` bound). Session dbus on an abstract socket (custom config, guest `/tmp` sockets are not usable by the shell uid). Host: headless aarch64 lodos-wl (`--features headless`, `LODOS_WL_NO_DMABUF=1`, '"${W}x${H}"', abstract `@lodos-t202`), frame via SIGUSR1 dump, `'"$PNG"'`.'
    echo
    echo "$1"
    [ -z "${2:-}" ] || { echo; echo '```text'; echo "$2"; echo '```'; }
  } >> "$tmp"
  mv "$tmp" "$DOC"
}
fail() { # $1 = message
  local tail_log=""
  [ -f "$GLOG_HOST" ] && tail_log=$(tail -60 "$GLOG_HOST")
  write_doc "Status: FAILED ($1). phoc log tail (last 60 lines):" "$tail_log"
  echo "$1" >&2
  exit 1
}

cleanup() {
  set +e
  "${ADB[@]}" shell "p=\$(cat $RUN/lodos-wl.pid 2>/dev/null); [ -n \"\$p\" ] && kill \$p 2>/dev/null; rm -f $RUN/lodos-wl.pid" >/dev/null 2>&1
  guest 'pkill -x phosh 2>/dev/null; pkill -x phoc 2>/dev/null; pkill -x foot 2>/dev/null; pkill -f "[l]odos-t202" 2>/dev/null; sleep 1; pkill -9 -x phosh 2>/dev/null; pkill -9 -x phoc 2>/dev/null; pkill -x elogind 2>/dev/null; pkill -x dbus-daemon 2>/dev/null; true' >/dev/null 2>&1
  "${ADB[@]}" forward --remove "localfilesystem:$CTLPC" >/dev/null 2>&1
  rm -f "$CTLPC"
  [ -z "$GPID" ] || { kill "$GPID" 2>/dev/null; wait "$GPID" 2>/dev/null; }
}
trap cleanup EXIT INT TERM

# 1. Check for /dev/mali0 and PanVK driver.
"${ADB[@]}" shell "test -e /dev/mali0" || { echo "MALI0 missing on phone" >&2; exit 2; }
[ -s "$GUEST_PANVK/libvulkan_panfrost.so" ] || { echo "PanVK driver not installed at $GUEST_PANVK" >&2; exit 2; }
[ -s "$GUEST_PANVK/$ICD_NAME" ] || { echo "PanVK ICD not installed at $ICD_GUEST" >&2; exit 2; }

# 2. Prepare guest: proot + rootfs (same as phone-guest-panvk.sh).
"${ADB[@]}" shell "mkdir -p $PROOT_DIR $L/tmp $L/rootfs $L/shm"
for f in libproot.so libproot-loader.so; do
  "${ADB[@]}" push "build/proot/arm64/$f" "$PROOT_DIR/$f" >/dev/null
  "${ADB[@]}" shell "chmod 755 $PROOT_DIR/$f"
done
TGZ=build/rootfs/debian-trixie-arm64-phone.tar.gz
if [ ! -f "$TGZ" ]; then
  echo "Phone rootfs tarball missing: $TGZ (run phone-guest-panvk.sh DRY_RUN first or fetch-rootfs.sh)"
  exit 2
fi
done_sha=$("${ADB[@]}" shell "cat $RFS/.lodos-rootfs-sha 2>/dev/null" | tr -d '\r' || true)
if [ "$done_sha" != "$SHA" ]; then
  "${ADB[@]}" push "$TGZ" "$L/rootfs/debian.tar.gz" >/dev/null
  "${ADB[@]}" shell "rm -rf $RFS && mkdir -p $RFS && cd $L/rootfs && toybox tar -xzf debian.tar.gz -C debian"
  "${ADB[@]}" shell "rm -f $L/rootfs/debian.tar.gz; rm -f $RFS/etc/resolv.conf; \
    printf 'nameserver 8.8.8.8\nnameserver 1.1.1.1\n' > $RFS/etc/resolv.conf; echo $SHA > $RFS/.lodos-rootfs-sha"
fi

# 3. Guest: patched wlroots (T191), phosh stack, ICD, u2a shim, session dbus config.
"${ADB[@]}" shell "mkdir -p $HOST/bin $RUN $RFS/run/host-xdg && chmod 700 $RUN"
# Idempotent by patch sha (T191).
bash scripts/tablet-wlroots-build.sh
guest 'export DEBIAN_FRONTEND=noninteractive; need=""; for p in phosh phoc squeekboard gnome-session-bin dbus-user-session dbus-daemon elogind libpam-elogind gnome-settings-daemon-common wayland-utils xkb-data fonts-dejavu-core libegl-mesa0 libgl1-mesa-dri libvulkan1 procps; do dpkg -s "$p" >/dev/null 2>&1 || need="$need $p"; done; [ -z "$need" ] || { apt-get update -q && apt-get install -y -q --no-install-recommends $need; apt-get clean; }'
"${ADB[@]}" shell "mkdir -p $RFS/etc/pam.d && printf 'auth sufficient pam_permit.so\naccount sufficient pam_permit.so\n' > $RFS/etc/pam.d/phosh"
"${ADB[@]}" shell "mkdir -p $RFS/usr/local/lib/lodos $GTH"
"${ADB[@]}" push build/u2a/libunix2abstract.so "$RFS/usr/local/lib/lodos/libunix2abstract.so" >/dev/null
"${ADB[@]}" shell "chmod 755 $RFS/usr/local/lib/lodos/libunix2abstract.so"
ESHIM=build/elogind-shim/libelogind_shim.so
ESRC=native/elogind-shim/elogind_shim.c
if [ ! -f "$ESHIM" ] || [ "$ESRC" -nt "$ESHIM" ]; then
  mkdir -p build/elogind-shim
  clang --target=aarch64-linux-gnu -O2 -Wall -fPIC -shared -nostdlib -fno-builtin -fuse-ld=lld -o "$ESHIM" "$ESRC"
fi
"${ADB[@]}" push "$ESHIM" "$RFS/usr/local/lib/lodos/libelogind_shim.so" >/dev/null
"${ADB[@]}" shell "mkdir -p $CGROUP_HOST && chmod 0777 $CGROUP_HOST && : > $CGROUP_HOST/cgroup.controllers && : > $CGROUP_HOST/cgroup.procs && : > $CGROUP_HOST/cgroup.subtree_control && chmod 0666 $CGROUP_HOST/cgroup.* && chmod 755 $RFS/usr/local/lib/lodos/libelogind_shim.so"
guest 'mkdir -p /var/lib/dbus /etc/machine-id.d; grep -qE "^[0-9a-f]{32}$" /etc/machine-id 2>/dev/null || dbus-uuidgen > /etc/machine-id; [ -e /var/lib/dbus/machine-id ] || ln -s /etc/machine-id /var/lib/dbus/machine-id; [ -e /usr/local/bin/phosh ] || ln -s /usr/libexec/phosh /usr/local/bin/phosh; true'

# 3. Host: push headless lodos-wl and start it on the abstract socket.
"${ADB[@]}" shell "mkdir -p $HOST/bin $RUN && chmod 700 $RUN && rm -f $RUN/lodos-wl $RUN/lodos-wl.lock $DUMP $RUN/lodos-wl.log $RUN/lodos-wl.pid"
"${ADB[@]}" push build/rs/arm64/lodos-wl "$HOST/bin/lodos-wl" >/dev/null
"${ADB[@]}" shell "chmod 755 $HOST/bin/lodos-wl"
"${ADB[@]}" shell "XKB_CONFIG_ROOT=$RFS/usr/share/X11/xkb LODOS_WL_NO_DMABUF=1 LODOS_WL_WIDTH=$W LODOS_WL_HEIGHT=$H LODOS_WL_DUMP=$DUMP LODOS_WL_CTL=@$CTLABS nohup $HOST/bin/lodos-wl $RUN/lodos-wl >$RUN/lodos-wl.log 2>&1 </dev/null & echo \$! >$RUN/lodos-wl.pid"
for _ in $(seq 1 100); do
  "${ADB[@]}" shell "grep -q 'listening on abstract @lodos-t202' $RUN/lodos-wl.log 2>/dev/null" && break
  sleep .1
done
"${ADB[@]}" shell "grep -q 'listening on abstract @lodos-t202' $RUN/lodos-wl.log" || { "${ADB[@]}" shell "cat $RUN/lodos-wl.log" || true; fail 'lodos-wl not listening'; }
PID_WL=$("${ADB[@]}" shell "cat $RUN/lodos-wl.pid" | tr -d '\r')

# 4. Guest: phoc config, session dbus config (abstract listen), session launcher.
printf '[core]\nxwayland=false\n\n[output:WL-1]\nmode=%dx%d\nscale=1\n' "$W" "$H" > "$OUT/phoc.ini"
"${ADB[@]}" push "$OUT/phoc.ini" "$GTH/phoc.ini" >/dev/null
guest "mkdir -p $GT && sed 's|<listen>unix:tmpdir=/tmp</listen>|<listen>unix:abstract=$GT/session-bus</listen>|' /usr/share/dbus-1/session.conf > $GT/session.conf && grep -q 'unix:abstract=$GT/session-bus' $GT/session.conf && echo session-conf-ok"
guest "mkdir -p /run/dbus /run/systemd/inhibit /var/lib/dbus && rm -f /run/dbus/pid && sed -e '/<user>messagebus<\\/user>/d' -e '/<pidfile>/d' -e 's|<listen>unix:path=/run/dbus/system_bus_socket</listen>|<listen>unix:abstract=$GT/system-bus</listen>|' /usr/share/dbus-1/system.conf > $GT/system.conf && grep -q 'unix:abstract=$GT/system-bus' $GT/system.conf && echo system-conf-ok"
cat > "$OUT/session.sh" <<'EOF'
#!/bin/sh
# Guest session payload (T202): session dbus, then phoc running phosh as its shell.
set -u
GT=/tmp/lodos-t202
export XDG_RUNTIME_DIR=/run/host-xdg
export DBUS_SYSTEM_BUS_ADDRESS=unix:abstract=$GT/system-bus
export DBUS_SESSION_BUS_ADDRESS=unix:abstract=$GT/session-bus
dbus-daemon --config-file=$GT/system.conf --nofork --nopidfile >$GT/sysbus.log 2>&1 &
for i in $(seq 1 100); do busctl --system list >/dev/null 2>&1 && break; sleep 0.1; done
LD_PRELOAD=/usr/local/lib/lodos/libelogind_shim.so:/usr/local/lib/lodos/libunix2abstract.so /usr/libexec/elogind >$GT/elogind.log 2>&1 &
for i in $(seq 1 100); do busctl --system list 2>/dev/null | grep -q org.freedesktop.login1 && break; sleep 0.1; done
echo "T202_LOGIND $(busctl --system list 2>/dev/null | grep -c org.freedesktop.login1)"
dbus-daemon --config-file=$GT/session.conf --fork --nopidfile >$GT/dbus.log 2>&1
export GSETTINGS_BACKEND=memory XDG_CURRENT_DESKTOP=Phosh:GNOME XDG_SESSION_TYPE=wayland XDG_SESSION_DESKTOP=phosh
export WAYLAND_DISPLAY=lodos-wl
export WLR_BACKENDS=wayland WLR_NO_HARDWARE_CURSORS=1 WLR_RENDERER=gles2 LODOS_WLR_NODRM=1 WLR_RENDERER_ALLOW_SOFTWARE=1
export GALLIUM_DRIVER=zink VK_ICD_FILENAMES=/opt/lodos-gpu/panvk/panfrost_icd.aarch64.json EGL_PLATFORM=surfaceless
export LODOS_U2A_PREFIX=/run/host-xdg LD_PRELOAD=/usr/local/lib/lodos/libunix2abstract.so
export LD_LIBRARY_PATH=/opt/wlr-lodos/lib:/usr/lib/aarch64-linux-gnu G_MESSAGES_DEBUG=all WLR_DEBUG=1
echo "T202_PHOSH_START $(date +%s)"
exec phoc -C $GT/phoc.ini -E /usr/libexec/phosh
EOF
"${ADB[@]}" push "$OUT/session.sh" "$GTH/session.sh" >/dev/null
"${ADB[@]}" shell "chmod 755 $GTH/session.sh"

# 5. Start the session in the guest (no DRM, zink renderer; no pixman fallback).
guest "pkill -x phoc 2>/dev/null; pkill -x phosh 2>/dev/null; pkill -x elogind 2>/dev/null; pkill -x dbus-daemon 2>/dev/null; sleep 1; rm -f $GT/phoc.log $GT/dbus.log $GT/sysbus.log $GT/elogind.log; true"
T0=$(date +%s)
guest "cd /tmp && $GT/session.sh >$GT/phoc.log 2>&1" &
GPID=$!

# 6. Wait for GL renderer, phosh readiness and a non-black GLES readback.
G_T=; P_T=; N_T=
for _ in $(seq 1 1200); do
  S=$("${ADB[@]}" shell "cat $GTH/phoc.log 2>/dev/null" | tr -d '\r' || true)
  if [ -z "$G_T" ] && grep -q 'GL renderer:' <<<"$S"; then G_T=$(( $(date +%s) - T0 )); fi
  if [ -z "$P_T" ] && grep -q 'Phosh ready after' <<<"$S"; then P_T=$(( $(date +%s) - T0 )); fi
  if [ -n "$P_T" ] && grep -Eq 'LODOS_NODRM shm commit .*nonblack=[1-9][0-9]*/' <<<"$S"; then N_T=$(( $(date +%s) - T0 )); break; fi
  if ! kill -0 "$GPID" 2>/dev/null; then
    printf '%s\n' "$S" > "$GLOG_HOST"
    fail 'session exited before a phosh GLES frame'
  fi
  sleep .5
done
printf '%s\n' "$("${ADB[@]}" shell "cat $GTH/phoc.log 2>/dev/null" | tr -d '\r' || true)" > "$GLOG_HOST"
"${ADB[@]}" shell "cat $RUN/lodos-wl.log" > "$WLOG_HOST" 2>/dev/null || true
[ -n "$N_T" ] || fail 'phosh did not reach a non-black GLES SHM readback within timeout'
R=$(sed -n 's/.*GL renderer: //p' "$GLOG_HOST" | tail -1)
[ -n "$R" ] || fail 'empty GL renderer string'
echo "PHOC_GL_RENDERER=$R"
case "$R" in *zink*|*Zink*) ;; *) fail "renderer is not zink: $R" ;; esac
case "$R" in *llvmpipe*|*softpipe*|*swrast*|*lavapipe*|*Lavapipe*) fail "software renderer: $R" ;; esac
case "$R" in *panvk*|*PanVK*) ;; *) fail "renderer is not PanVK: $R" ;; esac
echo "startup: gl_renderer=${G_T:-NA}s phosh_ready=${P_T:-NA}s first_nonblack=${N_T}s (wall from session launch)"

# 7. Let the lockscreen settle, unlock to the home overview, check phosh is alive, dump a frame.
sleep "$SECS_SETTLE"
wl() { python3 -I tools/wlctl.py "$CTLPC" "$@"; }
fx() { python3 -I -c 'import sys; print(round(float(sys.argv[1]) * float(sys.argv[2])))' "$1" "$2"; }
mean_diff() { # ppm a, ppm b -> fraction of sampled bytes that differ
  python3 -I - "$1" "$2" <<'PY'
import sys
a, b = (open(p, 'rb').read().split(b'\n', 3)[3] for p in sys.argv[1:3])
n = min(len(a), len(b)); st = max(1, n // 50000)
print(sum(a[i] != b[i] for i in range(0, n, st)) / len(range(0, n, st)))
PY
}
devdump() { # $1 = name -> $OUT/$1.ppm via the device ctl (device path, then adb pull)
  wl dump "$RUN/$1.ppm" >/dev/null && "${ADB[@]}" pull "$RUN/$1.ppm" "$OUT/$1.ppm" >/dev/null
}
rm -f "$CTLPC"
for _ in $(seq 100); do "${ADB[@]}" shell "grep -q 'control socket on @$CTLABS' $RUN/lodos-wl.log 2>/dev/null" && break; sleep .1; done
"${ADB[@]}" forward "localfilesystem:$CTLPC" "localabstract:$CTLABS" >/dev/null || fail 'adb forward of lodos-wl ctl failed'
devdump lock
for try in 1 2 3; do
  echo "unlock attempt $try"
  wl swipe "$(fx 0.5 "$W")" "$(fx 0.94 "$H")" "$(fx 0.5 "$W")" "$(fx 0.19 "$H")" 400; sleep 1
  wl type "1"; sleep 1
  wl tap "$(fx 0.5 "$W")" "$(fx 0.598 "$H")"; sleep 2.5
  devdump unlocked
  d=$(mean_diff "$OUT/lock.ppm" "$OUT/unlocked.ppm"); echo "diff vs lockscreen: $d"
  python3 -I -c 'import sys; sys.exit(0 if float(sys.argv[1]) > 0.02 else 1)' "$d" && break
  [ "$try" = 3 ] && fail "unlock failed (diff $d)"
  sleep 3
done
ALIVE=$(guest 'pgrep -x phosh >/dev/null && echo 1 || echo 0' 2>/dev/null | tr -d '\r' | tail -1 || true)
PHOSH_PID=$(guest 'pgrep -x phosh | head -1' 2>/dev/null | tr -d '\r' | tail -1 || true)
echo "PHOSH_ALIVE=${ALIVE:-0}"
[ "${ALIVE:-0}" = 1 ] || fail 'phosh not running at dump time'
echo "phosh pid=${PHOSH_PID:-NA}"
"${ADB[@]}" shell "kill -USR1 $PID_WL"
for _ in $(seq 1 150); do "${ADB[@]}" shell "test -s $DUMP" >/dev/null 2>&1 && break; sleep .2; done
sleep 2
"${ADB[@]}" pull "$DUMP" "$OUT/T202.ppm" >/dev/null
python3 -I scripts/ppm2png.py "$OUT/T202.ppm" "$PNG"
S=$(python3 -I - "$OUT/T202.ppm" <<'PY'
import sys
d=open(sys.argv[1],'rb').read()
parts=d.split(b'\n',3); w,h=map(int,parts[1].split()); px=parts[3]; st=w*3
vals=[px[y*st+x] for y in range(0,h,8) for x in range(0,st,24)]
m=sum(vals)/len(vals); print(round((sum((v-m)**2 for v in vals)/len(vals))**0.5,2))
PY
)
echo "PNG_STDDEV=$S"
awk -v s="$S" 'BEGIN{exit !(s>5)}' || fail "frame flat/black (stddev=$S)"

# 8. Stop everything started here and record the result.
cleanup; GPID=; trap - EXIT INT TERM
LEFT=$(guest 'pgrep -x phoc; pgrep -x phosh; pgrep -x foot; true' 2>/dev/null | tr -d '\r' || true)
[ -z "$LEFT" ] || echo "WARNING leftover guest processes: $LEFT"
write_doc "Status: PASS. renderer \`$R\`; startup (wall from session launch): GL renderer ${G_T:-NA}s, phosh ready ${P_T:-NA}s, first non-black GLES SHM readback ${N_T}s; phosh alive at dump; frame ${W}x${H}, luminance stddev $S. Image: \`$PNG\`. Notes: (1) same GL path as T171/T191: libEGL surfaceless has no DRM device on /dev/mali0, swrast winsys with GALLIUM_DRIVER=zink over PanVK ICD. (2) Session dbus and system bus on abstract sockets; elogind via the libelogind shim. (3) Unlock via wl_keyboard PIN (swipe + type '1' + Enter, pam_permit). Input through lodos-wl ctl socket (adb-forwarded abstract socket)."
echo "$PNG written (phosh on zink)"
