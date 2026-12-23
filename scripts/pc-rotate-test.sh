#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Purpose: phosh session on the PC with the host owning the orientation (wlroots patch 0009): starts it and leaves it
# running for tools/wlctl.py; the caller plays Android (`rotation` -> `resize W H`).
# Usage: scripts/pc-rotate-test.sh <dir with patched x86_64 libwlroots-0.18.so> <run dir> [client command]
#   env: W/H (610x1356), SCALE (1), HOLD (seconds, 60), ROTATES (1; 0 = old behaviour),
#        PHOC_MEMORY=1 (phoc does not see the session's gsettings, as in the app before 12-23)
#        AHB=1 (GPU rendering into the host's zero-copy buffers, as on Adreno; default 0 = pixman + shm)
# Shell lines written to <run dir>/gtmp/cmd run inside the session.
# Needs: pc (build/pc-rootfs, native/lodos-wl release build with --features headless)
set -euo pipefail
WT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ROOT=${LODOS_ROOT:-$WT}
LIB=$(realpath "$1"); RUN=$2; APP=${3:-}
W=${W:-610}; H=${H:-1356}
RFS=$ROOT/build/pc-rootfs
mkdir -p "$RUN/tmp" "$RUN/shm" "$RUN/gtmp"; chmod 700 "$RUN"; chmod 1777 "$RUN/shm" "$RUN/gtmp"
printf '[core]\nxwayland=false\n\n[output:WL-1]\nmode=%dx%d\nscale=%s\n' "$W" "$H" "${SCALE:-1}" >"$RUN/gtmp/phoc.ini"
install -m 755 "$WT/scripts/pc-phosh-session.sh" "$RUN/gtmp/session.sh"
sed -i 's/GSETTINGS_BACKEND=memory/GSETTINGS_BACKEND=dconf/' "$RUN/gtmp/session.sh"
[ "${PHOC_MEMORY:-0}" = 0 ] || sed -i 's/exec phoc/exec env GSETTINGS_BACKEND=memory phoc/' "$RUN/gtmp/session.sh"
cat >"$RUN/gtmp/client.sh" <<EOF
#!/bin/bash
export GSETTINGS_BACKEND=dconf
gsettings set sm.puri.phoc scale-to-fit true
rm -f /tmp/cmd; mkfifo /tmp/cmd
(exec 3<>/tmp/cmd; while read -r l <&3; do eval "\$l" 3<&-; done) &
(sleep 5; $APP) &
exec /usr/libexec/phosh --unlocked
EOF
chmod 755 "$RUN/gtmp/client.sh"
RENDER=(WLR_RENDERER=pixman); HOSTENV=()
if [ "${AHB:-0}" = 1 ]; then
  RENDER=(WLR_RENDERER=gles2 WLR_RENDERER_ALLOW_SOFTWARE=1 LODOS_WLR_NODRM=1 LODOS_WLR_AHB=1 LODOS_PRESENT_LOG=1 LODOS_AHB_WSI_SOCK=/run/host-xdg/ahb.sock)
  HOSTENV=(LODOS_AHB_WSI_SOCK="$RUN/ahb.sock" LODOS_AHB_UDMABUF=1 LODOS_WL_NO_DMABUF=1)
fi
env "${HOSTENV[@]}" LODOS_WL_WIDTH=$W LODOS_WL_HEIGHT=$H LODOS_WL_CTL=$RUN/ctl "$WT/native/lodos-wl/target/release/lodos-wl" "$RUN/lodos-wl" >"$RUN/wl.log" 2>&1 &
WL=$!
trap 'kill $WL ${G:-} 2>/dev/null || true' EXIT
for _ in $(seq 50); do [ -S "$RUN/lodos-wl" ] && break; sleep 0.1; done
PROOT_TMP_DIR=$RUN/tmp timeout "${HOLD:-60}" "$ROOT/build/proot/x86_64/proot" -0 -r "$RFS" --link2symlink --sysvipc --kill-on-exit \
  -b /dev -b /proc -b /sys -b "$RUN/shm:/dev/shm" -b "$RUN/gtmp:/tmp" -b "$RUN:/run/host-xdg" -b "$LIB:/opt/wlr" -w /root \
  /usr/bin/env -i HOME=/tmp/home USER=root PATH=/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin LANG=C.UTF-8 XDG_RUNTIME_DIR=/run/host-xdg \
  WAYLAND_DISPLAY=lodos-wl WLR_BACKENDS=wayland "${RENDER[@]}" WLR_NO_HARDWARE_CURSORS=1 LD_LIBRARY_PATH=/opt/wlr \
  LODOS_WL_HOST_ROTATES="${ROTATES:-1}" LODOS_SESSION_CLIENT=/tmp/client.sh LODOS_PHOSH_NOAUTH=0 \
  /tmp/session.sh /tmp/phoc.ini >"$RUN/guest.log" 2>&1 &
G=$!
wait $G || true
