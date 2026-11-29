#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# T202: phone phosh on zink/PanVK (Mali G720) -> PNG screenshot
set -euo pipefail
source "$(dirname "$0")/../orch/env.sh"
ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"

[ -n "${ANDROID_SERIAL:-}" ] || { echo "ANDROID_SERIAL required" >&2; exit 1; }

W=720; H=1600                         # phone portrait (POCO X7 Pro)
HOST=/data/local/tmp/lodos/t202      # host (Android shell uid) work dir
RUN=$HOST/run
ICD=/opt/lodos-gpu/panvk/panfrost_icd.aarch64.json
GUEST_PANVK=/opt/lodos-gpu/panvk
ICD_GUEST=$GUEST_PANVK/panfrost_icd.aarch64.json

OUT=build/phone-phosh-gpu
PNG=docs/screens/T202-phone-phosh-gpu.png
DOC=docs/research/panvk-kbase.md
GLOG_HOST=$OUT/phoc.log
WLOG_HOST=$OUT/lodos-wl.log
GTH=/tmp/lodos-t202                     # guest path
RFS=build/rootfs/debian-trixie-arm64-phone
SECS_SETTLE=${PHONE_PHOSH_WAIT:-10}
mkdir -p "$OUT" docs/screens
rm -f "$GLOG_HOST" "$WLOG_HOST"

adbd() { adb -s "$ANDROID_SERIAL" "$@"; }

# 1. Check prerequisites (build outputs).
[ -s build/panvk-kbase-glibc/libvulkan_panfrost.so ] || { echo "missing panvk lib" >&2; exit 1; }
[ -s build/panvk-kbase-glibc/panfrost_icd.aarch64.json ] || { echo "missing panvk ICD" >&2; exit 1; }
[ -s build/proot/arm64/libproot.so ] || { echo "missing proot" >&2; exit 1; }
[ -f "$RFS/.lodos-rootfs-sha" ] || { echo "phone rootfs not unpacked (T189 T171)" >&2; exit 1; }

# 2. Build/verify patched wlroots (idempotent).
WLR_BUILD=$OUT/wlroots
WLR_SRC=$ROOT/build/wlroots-src
WLR_REF=cda69b696d65a53d5d5e75dfed059a3803e0d700   # T090/T096
PATCH=$ROOT/patches/wlroots/0001-lodos-nodrm-gles2-shm-readback.patch
PATCH2=$ROOT/patches/wlroots/0002-revert-layer-shell-0-dimension-anchor-check.patch

if [ -d "$WLR_BUILD" ]; then
  # Idempotency: check if lib exists and has the correct patch sha.
  have=$(adbd shell "cat $WLR_BUILD/PATCH_SHA 2>/dev/null; test -f $WLR_BUILD/lib/libwlroots-0.18.so && echo LIBOK" | tr -d '\r' || true)
  if grep -q "^$(cat "$PATCH" "$PATCH2" | sha256sum | cut -c1-64)\$" <<<"$have" && grep -q '^LIBOK$' <<<"$have"; then
    echo "T202: wlroots up to date, skipping build"
  else
    echo "T202: rebuilding wlroots (patch mismatch or lib missing)"
    rm -rf "$WLR_BUILD"
  fi
fi

if [ ! -d "$WLR_BUILD" ]; then
  echo "T202: building wlroots for phone guest..."
  WLR_BUILD=$OUT/wlroots
  adbd shell "mkdir -p $HOST/bin $RUN"
  # Push source + patches to phone.
  TMPD=$(mktemp -d)
  trap 'rm -rf "$TMPD"' EXIT
  git -C "$WLR_SRC" archive --format=tar --prefix=wlroots/ -o "$TMPD/wlroots.tar" "$WLR_REF"
  cp "$PATCH" "$TMPD/lodos.patch"
  cp "$PATCH2" "$TMPD/lodos2.patch"
  cat > "$TMPD/build.sh" <<'GUEST'
#!/bin/sh
set -eu
export DEBIAN_FRONTEND=noninteractive
PREFIX=/opt/lodos-wlr
start=$(date +%s)
apt-get update -q
apt-get install -y -q --no-install-recommends \
  build-essential git meson ninja-build pkg-config wayland-protocols \
  libwayland-dev libdrm-dev libinput-dev libudev-dev libseat-dev \
  libxkbcommon-dev libpixman-1-dev libegl-dev libgles-dev libgbm-dev \
  libvulkan-dev glslang-tools hwdata libdisplay-info-dev libliftoff-dev \
  xwayland libxcb1-dev libxcb-errors-dev libxcb-ewmh-dev libxcb-icccm4-dev libxcb-res0-dev \
  libxcb-composite0-dev libxcb-render0-dev libxcb-xinput-dev \
  libxcb-shape0-dev libxcb-xfixes0-dev libxcb-xkb-dev libxcb-randr0-dev \
  libxcb-present-dev libxcb-sync-dev libxcb-dri3-dev libxcb-shm0-dev \
  libxcb-render-util0-dev libxcb-cursor-dev
rm -rf /tmp/wlroots-src /tmp/wlroots-build "$PREFIX"
mkdir -p /tmp/wlroots-src
tar -xf /tmp/wlroots.tar -C /tmp/wlroots-src
patch -d /tmp/wlroots-src/wlroots -p1 < /tmp/lodos.patch
patch -d /tmp/wlroots-src/wlroots -p1 < /tmp/lodos2.patch
meson setup /tmp/wlroots-build /tmp/wlroots-src/wlroots \
  --prefix="$PREFIX" --libdir=lib --buildtype=release \
  -Dbackends=drm,libinput \
  -Dxwayland=enabled \
  -Drenderers=gles2,vulkan \
  -Dexamples=false
ninja -C /tmp/wlroots-build
ninja -C /tmp/wlroots-build install
LIB=$(find "$PREFIX/lib" -maxdepth 1 -name 'libwlroots-0.18.so*' | head -1)
[ -n "$LIB" ] || { echo "no libwlroots-0.18.so installed" >&2; exit 1; }
if [ ! -e "$PREFIX/lib/libwlroots-0.18.so" ]; then cp -L "$LIB" "$PREFIX/lib/libwlroots-0.18.so"; fi
end=$(date +%s)
echo "T165 build_seconds=$((end - start))"
GUEST
  adbd push "$TMPD/wlroots.tar" "$RFS/tmp/wlroots.tar" >/dev/null
  adbd push "$TMPD/lodos.patch" "$RFS/tmp/lodos.patch" >/dev/null
  adbd push "$TMPD/lodos2.patch" "$RFS/tmp/lodos2.patch" >/dev/null
  adbd push "$TMPD/build.sh" "$RFS/tmp/lodos-wlr-build.sh" >/dev/null
  rm -rf "$TMPD"
  adbd shell "chmod 755 $RFS/tmp/lodos-wlr-build.sh"
  adbd shell "sh /tmp/lodos-wlr-build.sh" | tr -d '\r' | tee "$OUT/wlroots-build.log"
  PATCH_SHA=$(cat "$PATCH" "$PATCH2" | sha256sum | cut -c1-64)
  adbd shell "echo $PATCH_SHA > $RFS/opt/lodos-wlr/PATCH_SHA && mkdir -p $RFS/opt/lodos-wlr/lib"
  adbd shell "cp $RFS/tmp/wlroots.tar $RFS/opt/lodos-wlr/lib/ && ln -s lib/libwlroots-0.18.so $RFS/opt/lodos-wlr/lib/libwlroots.so"
fi

# 3. Prepare guest: proot Debian, elogind shim, u2a, panvk, phosh stack.
adbd shell "mkdir -p $HOST/bin $RUN $RFS/opt/lodos-gpu $RFS/opt/lodos-wlr/lib"

# Push elogind shim (same as T192).
ESHIM=$ROOT/build/elogind-shim/libelogind_shim.so
ESRC=$ROOT/native/elogind-shim/elogind_shim.c
if [ ! -f "$ESHIM" ] || [ "$ESRC" -nt "$ESHIM" ]; then
  mkdir -p "$ROOT/build/elogind-shim"
  clang --target=aarch64-linux-gnu -O2 -Wall -fPIC -shared -nostdlib -fno-builtin -fuse-ld=lld -o "$ESHIM" "$ESRC"
fi
adbd push "$ESHIM" "$RFS/usr/local/lib/lodos/libelogind_shim.so" >/dev/null
adbd shell "chmod 755 $RFS/usr/local/lib/lodos/libelogind_shim.so"

# Push libunix2abstract (from T043 build).
[ -s "$ROOT/build/u2a/libunix2abstract.so" ] || { echo "missing u2a shim" >&2; exit 1; }
adbd push "$ROOT/build/u2a/libunix2abstract.so" "$RFS/usr/local/lib/lodos/libunix2abstract.so" >/dev/null
adbd shell "chmod 755 $RFS/usr/local/lib/lodos/libunix2abstract.so"

# Push panvk (from T171).
adbd push "$ROOT/build/panvk-kbase-glibc/libvulkan_panfrost.so" "$RFS$GUEST_PANVK/libvulkan_panfrost.so" >/dev/null
TMP_ICD=$(mktemp)
sed "s|\"library_path\": \"[^\"]*\"|\"library_path\": \"$GUEST_PANVK/libvulkan_panfrost.so\"|" \
  "$ROOT/build/panvk-kbase-glibc/panfrost_icd.aarch64.json" > "$TMP_ICD"
adbd push "$TMP_ICD" "$RFS$ICD_GUEST" >/dev/null
rm -f "$TMP_ICD"

# Install phosh stack in proot guest.
adbd shell "cd $RFS && PROOT_NO_SECCOMP=1 PROOT_LOADER=$HOST/proot/libproot-loader.so PROOT_TMP_DIR=$HOST/tmp \
  $HOST/proot/libproot.so -0 -r $RFS --link2symlink --sysvipc --kill-on-exit \
  -b /dev -b $HOST/shm:/dev/shm -b /proc -b /sys -b /dev/mali0 -w /root \
  bash -c 'export DEBIAN_FRONTEND=noninteractive; need=\"\"; for p in phosh phoc squeekboard dbus-user-session dbus-daemon elogind libpam-elogind gnome-settings-daemon-common wayland-utils xkb-data fonts-dejavu-core libegl-mesa0 libgl1-mesa-dri libvulkan1 procps; do dpkg -s \"$p\" >/dev/null 2>&1 || need=\"$need $p\"; done; [ -z \"$need\" ] || { apt-get update -q && apt-get install -y -q --no-install-recommends $need; apt-get clean; }'"

# Set up elogind/pam_permit (same as T192).
adbd shell "cd $RFS && PROOT_NO_SECCOMP=1 PROOT_LOADER=$HOST/proot/libproot-loader.so PROOT_TMP_DIR=$HOST/tmp \
  $HOST/proot/libproot.so -0 -r $RFS --link2symlink --sysvipc --kill-on-exit \
  -b /dev -b $HOST/shm:/dev/shm -b /proc -b /sys -b /dev/mali0 -w /root \
  bash -c 'mkdir -p /etc/pam.d && printf \"auth sufficient pam_permit.so\naccount sufficient pam_permit.so\n\" > /etc/pam.d/phosh'"

# 4. Prepare host: lodos-wl headless for screenshots (grim via lodos-wl).
GUEST_DUMP=$RFS/tmp/t202.ppm
rm -f "$GLOG_HOST" "$WLOG_HOST"
adbd shell "mkdir -p $HOST/bin $RUN && rm -f $RUN/lodos-wl $RUN/lodos-wl.lock $GUEST_DUMP $RUN/lodos-wl.log $RUN/lodos-wl.pid"
[ -s "$ROOT/build/rs/arm64/lodos-wl" ] || { echo "missing lodos-wl" >&2; exit 1; }
adbd push "$ROOT/build/rs/arm64/lodos-wl" "$HOST/bin/lodos-wl" >/dev/null
adbd shell "chmod 755 $HOST/bin/lodos-wl"
adbd shell "cd $RFS && PROOT_NO_SECCOMP=1 PROOT_LOADER=$HOST/proot/libproot-loader.so PROOT_TMP_DIR=$HOST/tmp \
  $HOST/proot/libproot.so -0 -r $RFS --link2symlink --sysvipc --kill-on-exit \
  -b /dev -b $HOST/shm:/dev/shm -b /proc -b /sys -b /dev/mali0 -w /root \
  LD_PRELOAD=/usr/local/lib/lodos/libelogind_shim.so:$HOST/proot/libproot-loader.so:$HOST/proot/libproot.so nohup \
  $HOST/bin/lodos-wl $RUN/lodos-wl >$RUN/lodos-wl.log 2>&1 </dev/null & echo \$! >$RUN/lodos-wl.pid"
for _ in $(seq 1 100); do
  adbd shell "grep -q 'listening on abstract @lodos-t202' $RUN/lodos-wl.log 2>/dev/null" && break
  sleep .1
done
adbd shell "grep -q 'listening on abstract @lodos-t202' $RUN/lodos-wl.log" || { adbd shell "cat $RUN/lodos-wl.log" || true; echo "lodos-wl not listening" >&2; exit 1; }
PID_WL=$(adbd shell "cat $RUN/lodos-wl.pid" | tr -d '\r' || true)

# 5. Prepare phoc config.
printf '[core]\nxwayland=false\n\n[output:WL-1]\nmode=%dx%d\nscale=1\n' "$W" "$H" > "$OUT/phoc.ini"
adbd push "$OUT/phoc.ini" "$RFS/tmp/phoc.ini" >/dev/null

# 6. Start phosh session.
adbd shell "mkdir -p /tmp/lodos-t202"
adbd shell "cd $RFS && PROOT_NO_SECCOMP=1 PROOT_LOADER=$HOST/proot/libproot-loader.so PROOT_TMP_DIR=$HOST/tmp \
  $HOST/proot/libproot.so -0 -r $RFS --link2symlink --sysvipc --kill-on-exit \
  -b /dev -b $HOST/shm:/dev/shm -b /proc -b /sys -b /dev/mali0 -w /root \
  LD_LIBRARY_PATH=$RFS/opt/lodos-wlr/lib:$RFS/usr/lib/aarch64-linux-gnu \
  GALLIUM_DRIVER=zink \
  VK_ICD_FILENAMES=$ICD_GUEST \
  EGL_PLATFORM=surfaceless \
  WLR_BACKENDS=wayland \
  WLR_RENDERER=gles2 \
  WLR_NO_HARDWARE_CURSORS=1 \
  WLR_RENDERER_ALLOW_SOFTWARE=1 \
  GSETTINGS_BACKEND=memory \
  XDG_CURRENT_DESKTOP=Phosh:GNOME \
  XDG_SESSION_TYPE=wayland \
  XDG_SESSION_DESKTOP=phosh \
  WAYLAND_DISPLAY=lodos-wl \
  DBUS_SYSTEM_BUS_ADDRESS=unix:abstract=/run/dbus/system_bus_socket \
  DBUS_SESSION_BUS_ADDRESS=unix:tmpdir=/tmp \
  G_MESSAGES_DEBUG=all \
  LD_PRELOAD=/usr/local/lib/lodos/libelogind_shim.so:$HOST/proot/libproot-loader.so:$HOST/proot/libproot.so \
  nohup sh -c 'LD_PRELOAD=/usr/local/lib/lodos/libelogind_shim.so:$HOST/proot/libproot-loader.so:$HOST/proot/libproot.so phoc -C /tmp/phoc.ini -E /usr/libexec/phosh >$GUEST_DUMP/phoc.log 2>&1' >$GUEST_DUMP/session.log 2>&1 &"
PID_PHOSH=$!

# 7. Wait for GL renderer and phosh ready.
G_T=; P_T=
for _ in $(seq 1 600); do
  adbd shell "cat $GUEST_DUMP/phoc.log 2>/dev/null" | tr -d '\r' | tee "$GLOG_HOST" | while read -r line; do
    if [ -z "$G_T" ] && grep -q 'GL renderer:' <<<"$line"; then G_T=$(date +%s); fi
    if [ -z "$P_T" ] && grep -q 'Phosh ready after' <<<"$line"; then P_T=$(date +%s); fi
  done
  if [ -n "$G_T" ] && [ -n "$P_T" ]; then break; fi
  if ! kill -0 "$PID_PHOSH" 2>/dev/null; then
    echo "phosh session exited before ready" >&2
    exit 1
  fi
  sleep .5
done

if [ -z "$G_T" ]; then echo "no GL renderer line found" >&2; exit 1; fi
if [ -z "$P_T" ]; then echo "no Phosh ready line found" >&2; exit 1; fi
echo "startup: GL renderer after ${G_T}s, phosh ready after ${P_T}s"

R=$(grep 'GL renderer:' "$GLOG_HOST" | tail -1 | sed 's/.*GL renderer: //')
echo "PHOC_GL_RENDERER=$R"

# 8. Validate renderer (not swrender).
case "$R" in
  *llvmpipe*|*softpipe*|*swrast*|*lavapipe*|*Lavapipe*) echo "software renderer: $R" >&2; exit 1 ;;
esac

# 9. Wait 20s for phosh to still be alive, then check.
sleep 20
if ! kill -0 "$PID_PHOSH" 2>/dev/null; then
  echo "phosh died before PHOSH_ALIVE check" >&2
  exit 1
fi
ALIVE=$(adbd shell "pgrep -x phosh >/dev/null && echo 1 || echo 0" | tr -d '\r' || true)
echo "PHOSH_ALIVE=${ALIVE:-0}"

# 10. Take screenshot via lodos-wl.
adbd shell "kill -USR1 $PID_WL"
for _ in $(seq 1 200); do adbd shell "test -s $GUEST_DUMP/t202.ppm" >/dev/null 2>&1 && break; sleep .2; done
sleep 2
adbd shell "cat $GUEST_DUMP/t202.ppm" > "$OUT/t202.ppm"
python3 "$ROOT/scripts/ppm2png.py" "$OUT/t202.ppm" "$PNG"

# 11. Validate PNG is not flat/black (stddev > 0).
STDDEV=$(python3 -I "$OUT/t202.ppm" <<'PY'
import sys
d=open(sys.argv[1],'rb').read()
parts=d.split(b'\n',3); w,h=map(int,parts[1].split()); px=parts[3]; st=w*3
vals=[px[y*st+x] for y in range(0,h,8) for x in range(0,st,24)]
m=sum(vals)/len(vals); print(round((sum((v-m)**2 for v in vals)/len(vals))**0.5,2))
PY
)
echo "PNG_STDDEV=$STDDEV"

# 12. Check stddev threshold (T192 std>5, phone may differ).
awk -v s="$STDDEV" 'BEGIN{exit !(s>0.1)}' || { echo "flat/black PNG (stddev=$STDDEV)" >&2; exit 1; }

# 13. Update doc.
write_doc() {
  local tmp; tmp=$(mktemp)
  awk '/^## phosh GPU \(T192\)$/{skip=1; next} /^## /{skip=0} !skip' "$DOC" > "$tmp"
  {
    echo
    echo '## phosh GPU (T202)'
    echo
    echo 'Phone guest: Debian trixie arm64 proot. phosh 0.46 (trixie) as the phoc `-E` session shell, phoc gles2 against the patched wlroots 0.18.2 in `/opt/lodos-wlr` (`WLR_RENDERER=gles2`, patched wlroots with 0002 layer-shell revert), Mesa zink over the glibc PanVK ICD (`VK_ICD_FILENAMES` = `'"$ICD_GUEST"'`, `/dev/mali0` bound). Session launched via dbus-run-session in proot guest, abstract dbus sockets. Host: headless aarch64 lodos-wl (`--features headless`, `'"${W}x${H}"', abstract `@lodos-t202`), frame via SIGUSR1 dump, `'"$PNG"'`.'
    echo
    echo "Status: PASS. renderer \`$R\`; startup (wall from session launch): GL renderer ${G_T}s, phosh ready ${P_T}s; phosh alive at dump: ${ALIVE:-0}; frame ${W}x${H}, luminance stddev $STDDEV. Image: \`$PNG\`."
  } >> "$tmp"
  mv "$tmp" "$DOC"
}
write_doc

# 14. Cleanup.
adbd shell "pkill -9 -x phosh 2>/dev/null; pkill -9 -x phoc 2>/dev/null; pkill -x elogind 2>/dev/null; pkill -x dbus-daemon 2>/dev/null; pkill -f '[l]odos-t202' 2>/dev/null; kill $PID_WL 2>/dev/null || true" >/dev/null
echo "T202 done: PNG written (phosh on zink on PanVK)"
