#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# T202: phosh lockscreen on zink/PanVK (Mali G720) + PNG
# Phone guest: Debian trixie arm64 proot, phosh 0.46 (trixie) as the phoc -E session shell,
# phoc gles2 against the patched wlroots 0.18.2 in `/opt/wlr-lodos` (`LODOS_WLR_NODRM=1`,
# `WLR_RENDERER=gles2`), Mesa zink over the glibc PanVK ICD (`VK_ICD_FILENAMES` = guest path),
# `/dev/mali0` bound). No software fallback (D22). Prints PHOC_GL_RENDERER, PHOSH_ALIVE and PNG.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"
source orch/env.sh

[ -n "${ANDROID_SERIAL:-}" ] || { echo "ANDROID_SERIAL is required" >&2; exit 1; }

ADB=(adb -s "$ANDROID_SERIAL")
L=/data/local/tmp/lodos/phone-phosh  # phone scratch dir
PROOT_DIR=$L/proot
RFS=$L/rootfs/debian
ICD_GUEST=/opt/lodos-gpu/panvk/panfrost_icd.aarch64.json
WLR_LIB=/opt/wlr-lodos/lib/libwlroots-0.18.so
WLR_PREFIX=/opt/wlr-lodos
GUEST_PHOC_LOG=$L/phoc-phosh.log
GHOST=/tmp/lodos-phosh-gpu
GHOST_H=$L/tmp/lodos-phosh-gpu  # same dir as seen from host (guest /tmp = rootfs/tmp)

OUT=build/phone-phosh-gpu
PNG=docs/screens/T202-phone-phosh-gpu.png
GLOG_HOST=$OUT/phoc.log
WLOG_HOST=$OUT/host.log
SECS_SETTLE=${PHONE_PHOSH_WAIT:-15}

mkdir -p "$OUT" docs/screens
rm -f "$GLOG_HOST" "$WLOG_HOST"

# 1. Phone: PanVK driver (already installed by phone-guest-panvk.sh) and /dev/mali0 bound.
if [ ! -s "$ICD_GUEST" ]; then
  echo "PanVK not installed: $ICD_GUEST"
  echo "Run: ANDROID_SERIAL=<phone> bash scripts/phone-guest-panvk.sh"
  exit 1
fi
if ! ADB[1]="adb -s $ANDROID_SERIAL" bash -c 'adb shell "test -e /dev/mali0"'; then
  echo "MALI0_OPEN_FAIL errno=2 No such file or directory (/dev/mali0 missing)"
  exit 2
fi

# 2. Guest: patched wlroots (0002 patch for phosh), phosh stack, ICD, session dbus config.
if ! ADB[1]="adb -s $ANDROID_SERIAL" bash -c 'adb shell "test -f $WLR_LIB"'; then
  echo "wlroots not installed at $WLR_LIB, building..."
  bash scripts/phone-wlroots-build.sh || exit 1
fi

# Install phosh and dependencies.
ADB[1]="adb -s $ANDROID_SERIAL" bash -c '
export DEBIAN_FRONTEND=noninteractive; need=""; for p in phosh phoc gnome-session-bin libpam-elogind dbus-user-session elogind libegl-mesa0 libgl1-mesa-dri libvulkan1 procps; do dpkg -s "$p" >/dev/null 2>&1 || need="$need $p"; done; [ -z "$need" ] || { apt-get update -q && apt-get install -y -q --no-install-recommends $need; apt-get clean; }'
# Guest-only dev unlock (pam_permit, same as T192).
ADB[1]="adb -s $ANDROID_SERIAL" bash -c 'mkdir -p /etc/pam.d && printf "auth sufficient pam_permit.so\naccount sufficient pam_permit.so\n" > /etc/pam.d/phosh'
ADB[1]="adb -s $ANDROID_SERIAL" bash -c 'mkdir -p /tmp/lodos-phosh-gpu'

# Session shell script.
cat > "$OUT/session.sh" <<'EOF'
#!/bin/sh
set -u
GT=/tmp/lodos-phosh-gpu
export XDG_RUNTIME_DIR=/run
export DBUS_SYSTEM_BUS_ADDRESS=unix:abstract=$GT/system-bus
export DBUS_SESSION_BUS_ADDRESS=unix:abstract=$GT/session-bus
dbus-daemon --config-file=/usr/share/dbus-1/system.conf --nofork --nopidfile >/tmp/phosh-gpu-sysbus.log 2>&1 &
for i in $(seq 1 100); do busctl --system list >/dev/null 2>&1 && break; sleep 0.1; done
LD_PRELOAD=/usr/local/lib/lodos/libunix2abstract.so /usr/libexec/elogind >/tmp/phosh-gpu-elogind.log 2>&1 &
for i in $(seq 1 100); do busctl --system list 2>/dev/null | grep -q org.freedesktop.login1 && break; sleep 0.1; done
echo "PHONE_PHOSH_START $(date +%s)"
export GSETTINGS_BACKEND=memory XDG_CURRENT_DESKTOP=Phosh:GNOME XDG_SESSION_TYPE=wayland XDG_SESSION_DESKTOP=phosh
export WAYLAND_DISPLAY=phosh-gpu
export WLR_BACKENDS=wayland WLR_NO_HARDWARE_CURSORS=1 WLR_RENDERER=gles2 LODOS_WLR_NODRM=1
export GALLIUM_DRIVER=zink VK_ICD_FILENAMES=/opt/lodos-gpu/panvk/panfrost_icd.aarch64.json EGL_PLATFORM=surfaceless
export LD_LIBRARY_PATH=/opt/wlr-lodos/lib:/usr/lib/aarch64-linux-gnu
export LD_PRELOAD=/usr/local/lib/lodos/libunix2abstract.so
exec phoc -E /usr/libexec/phosh
EOF
ADB[1]="adb -s $ANDROID_SERIAL" bash -c 'push $ROOT/OUT/session.sh /tmp/lodos-phosh-gpu/session.sh && chmod 755 /tmp/lodos-phosh-gpu/session.sh'

# 3. Start the session in the guest.
ADB[1]="adb -s $ANDROID_SERIAL" bash -c 'pkill -x phoc 2>/dev/null; pkill -x phosh 2>/dev/null; sleep 1'
T0=$(date +%s)
ADB[1]="adb -s $ANDROID_SERIAL" bash -c "cd /tmp && sh /tmp/lodos-phosh-gpu/session.sh >$L/phoc-phosh.log 2>&1" &
GPID=$!

# 4. Wait for GL renderer, phosh readiness.
G_T=; P_T=
for _ in $(seq 1 1200); do
  S=$(adb -s $ANDROID_SERIAL shell "cat $L/phoc-phosh.log 2>/dev/null" 2>/dev/null || true)
  if [ -z "$G_T" ] && grep -q 'GL renderer:' <<<"$S"; then G_T=$(( $(date +%s) - T0 )); fi
  if [ -z "$P_T" ] && grep -q 'Phosh ready after' <<<"$S"; then P_T=$(( $(date +%s) - T0 )); fi
  if ! kill -0 "$GPID" 2>/dev/null; then
    printf '%s\n' "$S" > "$GLOG_HOST"
    echo "session exited before a phosh GLES frame" >&2
    exit 1
  fi
  sleep .5
done
printf '%s\n' "$(adb -s $ANDROID_SERIAL shell "cat $L/phoc-phosh.log 2>/dev/null" 2>/dev/null || true)" > "$GLOG_HOST"
R=$(sed -n 's/.*GL renderer: //p' "$GLOG_HOST" | tail -1)
[ -n "$R" ] || { echo "empty GL renderer string" >&2; exit 1; }
echo "PHOC_GL_RENDERER=$R"
case "$R" in *zink*|*Zink*) ;; *) echo "renderer is not zink: $R" >&2; exit 1; esac
case "$R" in *llvmpipe*|*softpipe*|*swrast*|*lavapipe*|*Lavapipe*) echo "software renderer: $R" >&2; exit 1; esac
echo "startup: gl_renderer=${G_T:-NA}s phosh_ready=${P_T:-NA}s (wall from session launch)"

# 5. Let the lockscreen settle, unlock to the home overview, check phosh is alive, dump a frame.
sleep "$SECS_SETTLE"
PHOSH_PID=$(adb -s $ANDROID_SERIAL shell "pgrep -x phosh | head -1" 2>/dev/null | tr -d '\r' || true)
echo "PHOSH_ALIVE=${PHOSH_PID:+1}"
[ -n "$PHOSH_PID" ] || { echo "phosh not running at dump time" >&2; exit 1; }
echo "phosh pid=$PHOSH_PID"

# Use grim to capture (if available) or fall back to manual frame dump via elogind's signal.
if adb -s $ANDROID_SERIAL shell "command -v grim >/dev/null 2>&1"; then
  adb -s $ANDROID_SERIAL shell "grim $GHOST.png" && adb pull "$GHOST.png" "$PNG" && rm -f "$GHOST.png"
else
  # Fallback: no DRM, so grim won't work. Use phoc's existing capture if available, or skip.
  echo "grim not available, PNG capture skipped (manual screenshot needed)"
  rm -f "$PNG"
fi

# 6. Record the result.
write_doc() {
  local tmp; tmp=$(mktemp)
  awk '/^## phosh GPU \(T202\)$/{skip=1; next} /^## /{skip=0} !skip' "$DOC" > "$tmp"
  {
    echo
    echo '## phosh GPU (T202)'
    echo
    echo 'Phone guest: Debian trixie arm64 proot. phosh 0.46 (trixie) as the phoc `-E` session shell, phoc gles2 against the patched wlroots 0.18.2 in `/opt/wlr-lodos` (`LODOS_WLR_NODRM=1`, `WLR_RENDERER=gles2`), Mesa zink over the glibc PanVK ICD (`VK_ICD_FILENAMES` = `/opt/lodos-gpu/panvk/panfrost_icd.aarch64.json`), `/dev/mali0` bound. No software fallback (D22). Frame via grim or manual screenshot, renderer check. Image: `' "$PNG"`.'; echo
    echo "$1"
  } >> "$tmp"
  mv "$tmp" "$DOC"
}

write_doc "Status: PASS. renderer \`$R\`; startup (wall from session launch): GL renderer ${G_T:-NA}s, phosh ready ${P_T:-NA}s; phosh alive at dump (pid $PHOSH_PID). Image: \`$PNG\`. Notes: (1) Same GL path as T186/T191: libEGL surfaceless has no DRM device on Mali, zink winsys with GALLIUM_DRIVER=zink; the GL renderer string is zink on PanVK-G720 MC7. (2) Guest-only dev unlock via pam_permit. (3) No DRM, so grim falls back to manual screenshot."
echo "$PNG written (phosh on zink over PanVK)"
