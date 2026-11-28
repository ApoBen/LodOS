#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# T192: phosh (session shell, lockscreen first) on phoc gles2 -> Mesa zink over the glibc Turnip ICD
# (direct KGSL, no vk-bridge), nested in a headless aarch64 lodos-wl on the tablet. Same host/guest
# transport and renderer setup as scripts/tablet-phoc-gpu.sh (T186): patched wlroots in /opt/wlr-lodos,
# abstract @lodos-lodos-wl through libunix2abstract (LODOS_U2A_PREFIX=/run/host-xdg).
# Session: guest session dbus (abstract socket, custom config) + phoc -E /usr/libexec/phosh.
# GSETTINGS_BACKEND=memory (R59). No software fallback (D22): a non-zink renderer fails the run.
# Prints PHOC_GL_RENDERER=<string>, PHOSH_ALIVE=1|0 and PNG_STDDEV=<value>. Uses TABLET_SERIAL only.
set -euo pipefail
source "$(dirname "$0")/tablet-guest-lib.sh"

W=${TABLET_PHOC_W:-1848}; H=${TABLET_PHOC_H:-2960}
HOST=/data/local/tmp/lodos/t192          # host (Android shell uid) work dir
RUN=$HOST/run                            # bound into the guest as /run/host-xdg
DUMP=$RUN/T192.ppm
GT=/tmp/lodos-t192                       # guest path
GTH=$RFS/tmp/lodos-t192                  # same directory as seen from the host (guest /tmp = rootfs/tmp)
ICD=/usr/share/vulkan/icd.d/lodos_freedreno_icd.json
CGROUP_HOST=$HOST/fake-cgroup           # elogind needs a cgroup2-shaped tree (guest-init.sh recipe)
EXTRA_BINDS="-b $RUN:/run/host-xdg -b $CGROUP_HOST:/sys/fs/cgroup"  # host lodos-wl socket dir + cgroup stub
export EXTRA_BINDS
OUT=build/tablet-phosh-gpu
PNG=docs/screens/T192-tablet-phosh-gpu.png
GLOG_HOST=$OUT/phoc.log
WLOG_HOST=$OUT/lodos-wl.log
SECS_SETTLE=${TABLET_PHOSH_WAIT:-15}
mkdir -p "$OUT" docs/screens
rm -f "$GLOG_HOST" "$WLOG_HOST"

[ -f build/rs/arm64/lodos-wl ] || { echo 'build/rs/arm64/lodos-wl missing: bash scripts/build-rs.sh native/lodos-wl --features headless' >&2; exit 1; }
# T192 a2: rebuild the headless host when its sources are newer (R40); the ctl abstract name needs it.
if [ -n "$(find native/lodos-wl/src -name '*.rs' -newer build/rs/arm64/lodos-wl -print -quit)" ]; then
  bash scripts/build-rs.sh native/lodos-wl --features headless
fi
[ -s build/u2a/libunix2abstract.so ] || { echo 'build/u2a/libunix2abstract.so missing (T043 build step)' >&2; exit 1; }

PID_WL=
GPID=
CTLPC=$PWD/$OUT/ctl.sock                 # PC unix socket, adb-forwarded to the device lodos-wl ctl (T192 a2)
CTLABS=lodos-t192-ctl                    # abstract name of the lodos-wl ctl socket (filesystem bind is denied to shell)
write_doc() { # $1 = status line, optional $2 = extra block
  local tmp; tmp=$(mktemp)
  awk '/^## phosh GPU \(T192\)$/{skip=1; next} /^## /{skip=0} !skip' "$DOC" > "$tmp"
  {
    echo
    echo '## phosh GPU (T192)'
    echo
    echo 'Tablet guest: Debian trixie arm64 proot. phosh 0.46 (trixie) as the phoc `-E` session shell, phoc gles2 against the patched wlroots 0.18.2 in `/opt/wlr-lodos` (`LODOS_WLR_NODRM=1`, `WLR_RENDERER=gles2`), Mesa zink over the glibc Turnip ICD (`VK_ICD_FILENAMES` = `'"$ICD"'`, `/dev/kgsl-3d0` bound). Session dbus on an abstract socket (custom config, guest `/tmp` sockets are not usable by the shell uid). Host: headless aarch64 lodos-wl (`--features headless`, `LODOS_WL_NO_DMABUF=1`, '"${W}x${H}"', abstract `@lodos-lodos-wl`), frame via SIGUSR1 dump, `'"$PNG"'`.'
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
  guest 'pkill -x phosh 2>/dev/null; pkill -x phoc 2>/dev/null; pkill -x foot 2>/dev/null; pkill -f "[l]odos-t192" 2>/dev/null; sleep 1; pkill -9 -x phosh 2>/dev/null; pkill -9 -x phoc 2>/dev/null; pkill -x elogind 2>/dev/null; pkill -x dbus-daemon 2>/dev/null; true' >/dev/null 2>&1
  "${ADB[@]}" forward --remove "localfilesystem:$CTLPC" >/dev/null 2>&1
  rm -f "$CTLPC"
  [ -z "$GPID" ] || { kill "$GPID" 2>/dev/null; wait "$GPID" 2>/dev/null; }
}
trap cleanup EXIT INT TERM

# 1. Guest: patched wlroots (T165), phosh stack, ICD, u2a shim, session dbus config.
"${ADB[@]}" shell "mkdir -p $HOST/bin $RUN $RFS/run/host-xdg && chmod 700 $RUN"
lodos_guest_prepare
# Idempotent by patch sha (T191).
bash scripts/tablet-wlroots-build.sh
guest 'export DEBIAN_FRONTEND=noninteractive; need=""; for p in phosh phoc squeekboard gnome-session-bin dbus-user-session dbus-daemon elogind libpam-elogind gnome-settings-daemon-common wayland-utils xkb-data fonts-dejavu-core libegl-mesa0 libgl1-mesa-dri libvulkan1 procps; do dpkg -s "$p" >/dev/null 2>&1 || need="$need $p"; done; [ -z "$need" ] || { apt-get update -q && apt-get install -y -q --no-install-recommends $need; apt-get clean; }'
# Guest-only dev unlock (same as scripts/pc-desktop.sh T042): phosh PAM service = pam_permit, else
# the default stack rejects the passcode (a4: unlock never left PHOSH_STATE_LOCKED).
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

# 2. Host: push headless lodos-wl (aarch64 Android) and start it on the abstract socket.
"${ADB[@]}" shell "mkdir -p $HOST/bin $RUN && chmod 700 $RUN && rm -f $RUN/lodos-wl $RUN/lodos-wl.lock $DUMP $RUN/lodos-wl.log $RUN/lodos-wl.pid"
"${ADB[@]}" push build/rs/arm64/lodos-wl "$HOST/bin/lodos-wl" >/dev/null
"${ADB[@]}" shell "chmod 755 $HOST/bin/lodos-wl"
"${ADB[@]}" shell "XKB_CONFIG_ROOT=$RFS/usr/share/X11/xkb LODOS_WL_NO_DMABUF=1 LODOS_WL_WIDTH=$W LODOS_WL_HEIGHT=$H LODOS_WL_DUMP=$DUMP LODOS_WL_CTL=@$CTLABS nohup $HOST/bin/lodos-wl $RUN/lodos-wl >$RUN/lodos-wl.log 2>&1 </dev/null & echo \$! >$RUN/lodos-wl.pid"
for _ in $(seq 1 100); do
  "${ADB[@]}" shell "grep -q 'listening on abstract @lodos-lodos-wl' $RUN/lodos-wl.log 2>/dev/null" && break
  sleep .1
done
"${ADB[@]}" shell "grep -q 'listening on abstract @lodos-lodos-wl' $RUN/lodos-wl.log" || { "${ADB[@]}" shell "cat $RUN/lodos-wl.log" || true; fail 'lodos-wl not listening'; }
PID_WL=$("${ADB[@]}" shell "cat $RUN/lodos-wl.pid" | tr -d '\r')

# 3. Guest: phoc config, session dbus config (abstract listen), session launcher.
printf '[core]\nxwayland=false\n\n[output:WL-1]\nmode=%dx%d\nscale=1\n' "$W" "$H" > "$OUT/phoc.ini"
"${ADB[@]}" push "$OUT/phoc.ini" "$GTH/phoc.ini" >/dev/null
guest "mkdir -p $GT && sed 's|<listen>unix:tmpdir=/tmp</listen>|<listen>unix:abstract=$GT/session-bus</listen>|' /usr/share/dbus-1/session.conf > $GT/session.conf && grep -q 'unix:abstract=$GT/session-bus' $GT/session.conf && echo session-conf-ok"
guest "mkdir -p /run/dbus /run/systemd/inhibit /var/lib/dbus && rm -f /run/dbus/pid && sed -e '/<user>messagebus<\\/user>/d' -e '/<pidfile>/d' -e 's|<listen>unix:path=/run/dbus/system_bus_socket</listen>|<listen>unix:abstract=$GT/system-bus</listen>|' /usr/share/dbus-1/system.conf > $GT/system.conf && grep -q 'unix:abstract=$GT/system-bus' $GT/system.conf && echo system-conf-ok"
cat > "$OUT/session.sh" <<'EOF'
#!/bin/sh
# Guest session payload (T192): session dbus, then phoc running phosh as its shell.
set -u
GT=/tmp/lodos-t192
export XDG_RUNTIME_DIR=/run/host-xdg
export DBUS_SYSTEM_BUS_ADDRESS=unix:abstract=$GT/system-bus
export DBUS_SESSION_BUS_ADDRESS=unix:abstract=$GT/session-bus
dbus-daemon --config-file=$GT/system.conf --nofork --nopidfile >$GT/sysbus.log 2>&1 &
for i in $(seq 1 100); do busctl --system list >/dev/null 2>&1 && break; sleep 0.1; done
LD_PRELOAD=/usr/local/lib/lodos/libelogind_shim.so:/usr/local/lib/lodos/libunix2abstract.so /usr/libexec/elogind >$GT/elogind.log 2>&1 &
for i in $(seq 1 100); do busctl --system list 2>/dev/null | grep -q org.freedesktop.login1 && break; sleep 0.1; done
echo "T192_LOGIND $(busctl --system list 2>/dev/null | grep -c org.freedesktop.login1)"
dbus-daemon --config-file=$GT/session.conf --fork --nopidfile >$GT/dbus.log 2>&1
export GSETTINGS_BACKEND=memory XDG_CURRENT_DESKTOP=Phosh:GNOME XDG_SESSION_TYPE=wayland XDG_SESSION_DESKTOP=phosh
export WAYLAND_DISPLAY=lodos-wl
export WLR_BACKENDS=wayland WLR_NO_HARDWARE_CURSORS=1 WLR_RENDERER=gles2 LODOS_WLR_NODRM=1 WLR_RENDERER_ALLOW_SOFTWARE=1
export GALLIUM_DRIVER=zink VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/lodos_freedreno_icd.json EGL_PLATFORM=surfaceless
export LODOS_U2A_PREFIX=/run/host-xdg LD_PRELOAD=/usr/local/lib/lodos/libunix2abstract.so
export LD_LIBRARY_PATH=/opt/wlr-lodos/lib:/usr/lib/aarch64-linux-gnu G_MESSAGES_DEBUG=all WLR_DEBUG=1
echo "T192_PHOSH_START $(date +%s)"
exec phoc -C $GT/phoc.ini -E /usr/libexec/phosh
EOF
"${ADB[@]}" push "$OUT/session.sh" "$GTH/session.sh" >/dev/null
"${ADB[@]}" shell "chmod 755 $GTH/session.sh"

# 4. Start the session in the guest (no DRM, zink renderer; no pixman fallback).
guest "pkill -x phoc 2>/dev/null; pkill -x phosh 2>/dev/null; pkill -x elogind 2>/dev/null; pkill -x dbus-daemon 2>/dev/null; sleep 1; rm -f $GT/phoc.log $GT/dbus.log $GT/sysbus.log $GT/elogind.log; true"
T0=$(date +%s)
guest "cd /tmp && $GT/session.sh >$GT/phoc.log 2>&1" &
GPID=$!

# 5. Wait for GL renderer, phosh readiness and a non-black GLES readback.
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
echo "startup: gl_renderer=${G_T:-NA}s phosh_ready=${P_T:-NA}s first_nonblack=${N_T}s (wall from session launch)"

# 6. Let the lockscreen settle, unlock to the home overview, check phosh is alive, dump a frame.
sleep "$SECS_SETTLE"
# The bare lockscreen is mostly black (stddev ~7.8), so unlock to the home screen (T192 a3).
# Keyboard path (wl_keyboard via lodos-wl ctl): swipe up reveals keypad, then type digit + Enter.
# This worked in a2 (diff>0.02, PHOSH_ALIVE=1). Touch-tap unlock did NOT work at 1848x2960 (a3 attempt).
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
  # a3 run: the digit lands in the passcode field but Enter does not submit; tap the Unlock button.
  wl type "1"; sleep 1
  wl tap "$(fx 0.5 "$W")" "$(fx 0.598 "$H")"; sleep 2.5
  devdump unlocked
  d=$(mean_diff "$OUT/lock.ppm" "$OUT/unlocked.ppm"); echo "diff vs lockscreen: $d"
  python3 -I -c 'import sys; sys.exit(0 if float(sys.argv[1]) > 0.02 else 1)' "$d" && break
  [ "$try" = 3 ] && fail "unlock failed (diff $d)"
  sleep 3
done
# Best-effort: open full app grid ("Show All Apps") for a brighter frame; ignore failure.
wl tap "$(fx 0.5 "$W")" "$(fx 0.154 "$H")" 2>/dev/null || true; sleep 2
ALIVE=$(guest 'pgrep -x phosh >/dev/null && echo 1 || echo 0' 2>/dev/null | tr -d '\r' | tail -1 || true)
PHOSH_PID=$(guest 'pgrep -x phosh | head -1' 2>/dev/null | tr -d '\r' | tail -1 || true)
echo "PHOSH_ALIVE=${ALIVE:-0}"
[ "${ALIVE:-0}" = 1 ] || fail 'phosh not running at dump time'
echo "phosh pid=${PHOSH_PID:-NA}"
"${ADB[@]}" shell "kill -USR1 $PID_WL"
for _ in $(seq 1 150); do "${ADB[@]}" shell "test -s $DUMP" >/dev/null 2>&1 && break; sleep .2; done
sleep 2
"${ADB[@]}" pull "$DUMP" "$OUT/T192.ppm" >/dev/null
python3 -I scripts/ppm2png.py "$OUT/T192.ppm" "$PNG"
S=$(python3 -I - "$OUT/T192.ppm" <<'PY'
import sys
d=open(sys.argv[1],'rb').read()
parts=d.split(b'\n',3); w,h=map(int,parts[1].split()); px=parts[3]; st=w*3
vals=[px[y*st+x] for y in range(0,h,8) for x in range(0,st,24)]
m=sum(vals)/len(vals); print(round((sum((v-m)**2 for v in vals)/len(vals))**0.5,2))
PY
)
echo "PNG_STDDEV=$S"
awk -v s="$S" 'BEGIN{exit !(s>5)}' || fail "frame flat/black (stddev=$S)"

# 7. Stop everything started here and record the result.
cleanup; GPID=; trap - EXIT INT TERM
LEFT=$(guest 'pgrep -x phoc; pgrep -x phosh; pgrep -x foot; true' 2>/dev/null | tr -d '\r' || true)
[ -z "$LEFT" ] || echo "WARNING leftover guest processes: $LEFT"
write_doc "Status: PASS. renderer \`$R\`; startup (wall from session launch): GL renderer ${G_T:-NA}s, phosh ready ${P_T:-NA}s, first non-black GLES SHM readback ${N_T}s; phosh alive at dump; frame ${W}x${H}, luminance stddev $S. Image: \`$PNG\`. Notes: (1) same GL path as T186/T191: libEGL surfaceless has no DRM device on KGSL, swrast winsys with GALLIUM_DRIVER=zink; WLR_RENDERER_ALLOW_SOFTWARE=1 only lifts wlroots' software flag; the GL renderer string is zink on Turnip. (2) Session dbus and system bus on abstract sockets; elogind via the libelogind shim. (3) Unlock via wl_keyboard PIN (swipe + type '1' + Enter, pam_permit). Input through lodos-wl ctl socket (adb-forwarded abstract socket)."
echo "$PNG written (phosh on zink)"
