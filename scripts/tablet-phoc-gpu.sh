#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# T186: phoc on Mesa zink over the glibc Turnip ICD (direct KGSL, no vk-bridge), nested in a
# headless aarch64 lodos-wl on the tablet. Host lodos-wl listens on abstract @lodos-lodos-wl; the
# guest phoc/foot reach it through libunix2abstract (LODOS_U2A_PREFIX=/run/host-xdg), as T043 did.
# Renderer: WLR_RENDERER=gles2 with LODOS_WLR_NODRM=1 on the patched /opt/wlr-lodos wlroots.
# No software fallback (D22): a pixman/llvmpipe renderer fails the run.
# Prints PHOC_GL_RENDERER=<string> and PNG_STDDEV=<value>. Uses TABLET_SERIAL only.
set -euo pipefail
source "$(dirname "$0")/tablet-guest-lib.sh"

W=${TABLET_PHOC_W:-1848}; H=${TABLET_PHOC_H:-2960}
HOST=/data/local/tmp/lodos/t186          # host (Android shell uid) work dir
RUN=$HOST/run                            # bound into the guest as /run/host-xdg
DUMP=$RUN/T186.ppm
GT=/tmp/lodos-t186                       # guest path
GTH=$RFS/tmp/lodos-t186                  # same directory as seen from the host (guest /tmp = rootfs/tmp)
ICD=/usr/share/vulkan/icd.d/lodos_freedreno_icd.json
EXTRA_BINDS="-b $RUN:/run/host-xdg"     # host lodos-wl socket dir for every guest call
export EXTRA_BINDS
OUT=build/tablet-phoc-gpu
PNG=${OUT_PNG:-docs/screens/T186-tablet-phoc-gpu.png}
# PHOC_RENDERER=zink (default: gles2 on zink/Turnip) | pixman (CPU renderer, same scene; T191 y-flip check)
RENDERER=${PHOC_RENDERER:-zink}
case "$RENDERER" in zink|pixman) ;; *) echo "PHOC_RENDERER must be zink or pixman" >&2; exit 2 ;; esac
GLOG_HOST=$OUT/phoc.log
WLOG_HOST=$OUT/lodos-wl.log
mkdir -p "$OUT" docs/screens
rm -f "$GLOG_HOST" "$WLOG_HOST"

[ -f build/rs/arm64/lodos-wl ] || { echo 'build/rs/arm64/lodos-wl missing: bash scripts/build-rs.sh native/lodos-wl --features headless' >&2; exit 1; }
[ -s build/u2a/libunix2abstract.so ] || { echo 'build/u2a/libunix2abstract.so missing (T043 build step)' >&2; exit 1; }

PID_WL=
GPID=
write_doc() { # $1 = status line, optional $2 = extra block
  # Only the default T186 capture owns the "## phoc GPU (T186)" section; other PNG/renderer runs (T191) do not.
  [ "$RENDERER" = zink ] && [ "$PNG" = docs/screens/T186-tablet-phoc-gpu.png ] || return 0
  local tmp; tmp=$(mktemp)
  awk '/^## phoc GPU \(T186\)$/{skip=1; next} /^## /{skip=0} !skip' "$DOC" > "$tmp"
  {
    echo
    echo '## phoc GPU (T186)'
    echo
    echo 'Tablet guest: Debian trixie arm64 proot. phoc (Debian trixie) against the patched wlroots 0.18.2 in `/opt/wlr-lodos` (T165, `LODOS_WLR_NODRM=1`, `WLR_RENDERER=gles2`), Mesa zink over the glibc Turnip ICD (`VK_ICD_FILENAMES` = `'"$ICD"'`, `/dev/kgsl-3d0` bound). Host: headless aarch64 lodos-wl (`--features headless`, `LODOS_WL_NO_DMABUF=1`, '"${W}x${H}"', abstract `@lodos-lodos-wl`), frame via SIGUSR1 dump, `docs/screens/T186-tablet-phoc-gpu.png`.'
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
  guest 'pkill -f "[l]odos-t186" 2>/dev/null; pkill -x foot 2>/dev/null; pkill -x phoc 2>/dev/null; true' >/dev/null 2>&1
  [ -z "$GPID" ] || { kill "$GPID" 2>/dev/null; wait "$GPID" 2>/dev/null; }
}
trap cleanup EXIT INT TERM

# 1. Guest: patched wlroots (T165), packages, ICD, u2a shim.
"${ADB[@]}" shell "mkdir -p $HOST/bin $RUN $RFS/run/host-xdg && chmod 700 $RUN"
lodos_guest_prepare
# Always run: tablet-wlroots-build.sh is idempotent by patch sha and rebuilds only when the patch changed (T191).
bash scripts/tablet-wlroots-build.sh
guest 'export DEBIAN_FRONTEND=noninteractive; need=""; for p in phoc foot xkb-data fonts-dejavu-core libegl-mesa0 libgl1-mesa-dri libvulkan1 procps; do dpkg -s "$p" >/dev/null 2>&1 || need="$need $p"; done; [ -z "$need" ] || { apt-get update -q && apt-get install -y -q --no-install-recommends $need; }'
"${ADB[@]}" shell "mkdir -p $RFS/usr/local/lib/lodos $GTH"
"${ADB[@]}" push build/u2a/libunix2abstract.so "$RFS/usr/local/lib/lodos/libunix2abstract.so" >/dev/null
"${ADB[@]}" shell "chmod 755 $RFS/usr/local/lib/lodos/libunix2abstract.so"

# 2. Host: push headless lodos-wl (aarch64 Android) and start it on the abstract socket.
"${ADB[@]}" shell "mkdir -p $HOST/bin $RUN && chmod 700 $RUN && rm -f $RUN/lodos-wl $RUN/lodos-wl.lock $DUMP $RUN/lodos-wl.log $RUN/lodos-wl.pid"
"${ADB[@]}" push build/rs/arm64/lodos-wl "$HOST/bin/lodos-wl" >/dev/null
"${ADB[@]}" shell "chmod 755 $HOST/bin/lodos-wl"
"${ADB[@]}" shell "XKB_CONFIG_ROOT=$RFS/usr/share/X11/xkb LODOS_WL_NO_DMABUF=1 LODOS_WL_WIDTH=$W LODOS_WL_HEIGHT=$H LODOS_WL_DUMP=$DUMP nohup $HOST/bin/lodos-wl $RUN/lodos-wl >$RUN/lodos-wl.log 2>&1 </dev/null & echo \$! >$RUN/lodos-wl.pid"
for _ in $(seq 1 100); do
  "${ADB[@]}" shell "grep -q 'listening on abstract @lodos-lodos-wl' $RUN/lodos-wl.log 2>/dev/null" && break
  sleep .1
done
"${ADB[@]}" shell "grep -q 'listening on abstract @lodos-lodos-wl' $RUN/lodos-wl.log" || { "${ADB[@]}" shell "cat $RUN/lodos-wl.log" || true; fail 'lodos-wl not listening'; }
PID_WL=$("${ADB[@]}" shell "cat $RUN/lodos-wl.pid" | tr -d '\r')

# 3. Guest: phoc config + foot payload.
printf '[core]\nxwayland=false\n\n[output:WL-1]\nmode=%dx%d\nscale=1\n' "$W" "$H" > "$OUT/phoc.ini"
"${ADB[@]}" push "$OUT/phoc.ini" "$GTH/phoc.ini" >/dev/null
cat > "$OUT/foot.sh" <<'EOF'
#!/bin/sh
printf '\033[1mLodOS T186\033[0m  phoc GLES2 on zink/Turnip (tablet)\n'
for row in 0 1 2 3 4 5 6 7 8 9 10 11; do
  for col in 0 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do printf '\033[48;5;%dm    ' $((row * 16 + col)); done
  printf '\033[0m\n'
done
sleep 100000
EOF
"${ADB[@]}" push "$OUT/foot.sh" "$GTH/foot.sh" >/dev/null
"${ADB[@]}" shell "chmod 755 $GTH/foot.sh"

# 4. Start phoc (gles2 -> zink/Turnip, no DRM, no pixman fallback) in the guest.
# Mesa's surfaceless platform has no DRM device on this tablet (KGSL), so libEGL falls back to the
# swrast winsys with GALLIUM_DRIVER=zink; the GL device is then flagged MESA_device_software by
# wlroots. WLR_RENDERER_ALLOW_SOFTWARE only lifts that check: the GL renderer is zink on Turnip
# (verified from the GL renderer string below), not llvmpipe.
T0=$(date +%s)
if [ "$RENDERER" = pixman ]; then
  RENV="WLR_RENDERER=pixman"
else
  RENV="WLR_RENDERER=gles2 LODOS_WLR_NODRM=1 WLR_RENDERER_ALLOW_SOFTWARE=1 GALLIUM_DRIVER=zink VK_ICD_FILENAMES=$ICD EGL_PLATFORM=surfaceless"
fi
guest "cd /tmp && env XDG_RUNTIME_DIR=/run/host-xdg WAYLAND_DISPLAY=lodos-wl LODOS_U2A_PREFIX=/run/host-xdg LD_PRELOAD=/usr/local/lib/lodos/libunix2abstract.so LD_LIBRARY_PATH=/opt/wlr-lodos/lib:/usr/lib/aarch64-linux-gnu G_MESSAGES_DEBUG=all WLR_DEBUG=1 WLR_BACKENDS=wayland $RENV WLR_NO_HARDWARE_CURSORS=1 phoc -C $GT/phoc.ini -E \"foot $GT/foot.sh\" >$GT/phoc.log 2>&1" &
GPID=$!

# 5. Wait for GL renderer, the nested surface and a non-black GLES readback.
G_T=; N_T=; X_T=
for _ in $(seq 1 1200); do
  S=$("${ADB[@]}" shell "cat $GTH/phoc.log 2>/dev/null; echo ====; cat $RUN/lodos-wl.log 2>/dev/null" | tr -d '\r' || true)
  P=${S%%====*}; W_LOG=${S#*====}; LOGSNAP=$P
  if [ -z "$G_T" ] && grep -q 'GL renderer:' <<<"$P"; then G_T=$(( $(date +%s) - T0 )); fi
  if [ -z "$X_T" ] && grep -q 'new xdg_toplevel' <<<"$W_LOG"; then X_T=$(( $(date +%s) - T0 )); fi
  if [ "$RENDERER" = zink ] && grep -Eq 'LODOS_NODRM shm commit .*nonblack=[1-9][0-9]*/' <<<"$P"; then N_T=$(( $(date +%s) - T0 )); break; fi
  if [ "$RENDERER" = pixman ] && [ -n "$X_T" ]; then N_T=$(( $(date +%s) - T0 )); break; fi
  if ! kill -0 "$GPID" 2>/dev/null; then
    "${ADB[@]}" shell "cat $GTH/phoc.log" > "$GLOG_HOST" 2>/dev/null || true
    fail 'phoc exited before a GLES frame'
  fi
  sleep .5
done
printf '%s\n' "${LOGSNAP:-}" > "$GLOG_HOST"
"${ADB[@]}" shell "cat $RUN/lodos-wl.log" > "$WLOG_HOST" 2>/dev/null || true
if [ "$RENDERER" = pixman ]; then
  [ -n "$X_T" ] || fail 'no nested toplevel within timeout (pixman)'
  R=pixman
  echo "PHOC_RENDERER=pixman"
else
  [ -n "$N_T" ] || fail 'no non-black GLES SHM readback within timeout'
  R=$(sed -n 's/.*GL renderer: //p' "$GLOG_HOST" | tail -1)
  [ -n "$R" ] || fail 'empty GL renderer string'
  echo "PHOC_GL_RENDERER=$R"
  case "$R" in *zink*|*Zink*) ;; *) fail "renderer is not zink: $R" ;; esac
  case "$R" in *llvmpipe*|*softpipe*|*swrast*|*lavapipe*|*Lavapipe*) fail "software renderer: $R" ;; esac
fi
echo "startup: gl_renderer=${G_T:-NA}s new_toplevel=${X_T:-NA}s first_nonblack=${N_T}s (wall from phoc launch)"

# 6. Let the scene settle, then dump a frame from the host lodos-wl.
sleep "${TABLET_PHOC_WAIT:-5}"
"${ADB[@]}" shell "kill -USR1 $PID_WL"
for _ in $(seq 1 150); do "${ADB[@]}" shell "test -s $DUMP" >/dev/null 2>&1 && break; sleep .2; done
sleep 2
"${ADB[@]}" pull "$DUMP" "$OUT/T186.ppm" >/dev/null
python3 -I scripts/ppm2png.py "$OUT/T186.ppm" "$PNG"
S=$(python3 -I - "$OUT/T186.ppm" <<'PY'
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
LEFT=$(guest 'pgrep -x phoc; pgrep -x foot; true' 2>/dev/null | tr -d '\r' || true)
[ -z "$LEFT" ] || echo "WARNING leftover guest processes: $LEFT"
write_doc "Status: PASS. renderer \`$R\`; startup (wall from phoc launch): GL renderer ${G_T:-NA}s, nested toplevel ${X_T:-NA}s, first non-black GLES SHM readback ${N_T}s; frame ${W}x${H}, luminance stddev $S. Image: \`$PNG\`. Notes: (1) libEGL's surfaceless display has no DRM device on KGSL and falls back to the swrast winsys with GALLIUM_DRIVER=zink; wlroots flags that device as software, so WLR_RENDERER_ALLOW_SOFTWARE=1 is set. The renderer is zink on Turnip (not llvmpipe); the GL renderer string is the evidence. (2) The frame is vertically flipped (same y-flip as T164); not fixed here. (3) phoc's first commits are black until foot paints (~4 s)." ""
echo "$PNG written (renderer $RENDERER)"
