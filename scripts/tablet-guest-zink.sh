#!/usr/bin/env bash
# Run the glesprobe GLES test in Debian arm64 proot on the tablet via Mesa zink
# over the glibc Turnip Vulkan ICD (direct KGSL, no vk-bridge).
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"
source orch/env.sh
[ -n "${TABLET_SERIAL:-}" ] || { echo "TABLET_SERIAL is required" >&2; exit 1; }
ADB=(adb -s "$TABLET_SERIAL")
L=/data/local/tmp/lodos-tab
PROOT_DIR=$L/proot
RFS=$L/rootfs/debian
TB=build/rootfs/debian-trixie-arm64.tar.xz
DOC=docs/research/turnip-tablet.md

[ -s build/turnip-glibc/libvulkan_freedreno.so ] || bash scripts/build-turnip-glibc.sh
[ -f "$TB" ] || bash scripts/fetch-rootfs.sh
[ -f build/proot/arm64/libproot.so ] || bash scripts/build-proot.sh

# Same rootfs/proot preparation as scripts/tablet-guest-turnip.sh (T144).
"${ADB[@]}" shell "mkdir -p $PROOT_DIR $L/tmp $L/rootfs $L/shm"
for f in libproot.so libproot-loader.so; do
  "${ADB[@]}" push "build/proot/arm64/$f" "$PROOT_DIR/$f" >/dev/null
  "${ADB[@]}" shell "chmod 755 $PROOT_DIR/$f"
done
sha=$(sha256sum "$TB" | cut -d' ' -f1)
tgz=build/rootfs/debian-trixie-arm64-tablet.tar.gz
if [ ! -f "$tgz" ] || [ "$(cat "$tgz.src-sha" 2>/dev/null || true)" != "$sha" ]; then
  unpack=build/rootfs/tablet-unpack
  rm -rf "$unpack"
  mkdir -p "$unpack"
  tar -xJf "$TB" -C "$unpack"
  # Toybox tar cannot create hardlinks under this Android security context.
  tar --hard-dereference -czf "$tgz.part" -C "$unpack" .
  rm -rf "$unpack"
  mv "$tgz.part" "$tgz"
  echo "$sha" > "$tgz.src-sha"
fi
done_sha=$("${ADB[@]}" shell "cat $RFS/.lodos-rootfs-sha 2>/dev/null" | tr -d '\r' || true)
if [ "$done_sha" != "$sha" ]; then
  "${ADB[@]}" push "$tgz" "$L/rootfs/debian.tar.gz" >/dev/null
  "${ADB[@]}" shell "rm -rf $RFS && mkdir -p $RFS && cd $L/rootfs && toybox tar -xzf debian.tar.gz -C debian"
  "${ADB[@]}" shell "rm -f $L/rootfs/debian.tar.gz; rm -f $RFS/etc/resolv.conf; \
    printf 'nameserver 8.8.8.8\nnameserver 1.1.1.1\n' > $RFS/etc/resolv.conf; echo $sha > $RFS/.lodos-rootfs-sha"
fi

# T144 artifacts: glibc Turnip ICD + library (needed by zink through the Vulkan loader).
"${ADB[@]}" shell "mkdir -p $RFS/usr/lib/aarch64-linux-gnu/lodos $RFS/usr/share/vulkan/icd.d $RFS/tmp"
"${ADB[@]}" push build/turnip-glibc/libvulkan_freedreno.so "$RFS/usr/lib/aarch64-linux-gnu/lodos/libvulkan_freedreno.so" >/dev/null
"${ADB[@]}" push build/turnip-glibc/freedreno_icd.json "$RFS/usr/share/vulkan/icd.d/lodos_freedreno_icd.json" >/dev/null
"${ADB[@]}" push tools/glesprobe/glesprobe.c "$RFS/tmp/glesprobe.c" >/dev/null

guest() {
  local cmd=$1 q
  q=$(printf '%s' "$cmd" | sed "s/'/'\\\\''/g")
  "${ADB[@]}" shell "mkdir -p $L/shm && chmod 1777 $L/shm && cd $L && \
    PROOT_NO_SECCOMP=1 PROOT_LOADER=$PROOT_DIR/libproot-loader.so PROOT_TMP_DIR=$L/tmp \
    $PROOT_DIR/libproot.so -0 -r $RFS --link2symlink --sysvipc --kill-on-exit \
    -b /dev -b $L/shm:/dev/shm -b /proc -b /sys -b /dev/kgsl-3d0 -w /root \
    /usr/bin/env -i HOME=/root PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin TERM=xterm \
    /bin/sh -c '$q'"
}

# Only install what is missing (T144 already provides gcc/libc6-dev/libvulkan1).
guest 'export DEBIAN_FRONTEND=noninteractive; need=""; for p in gcc libc6-dev libvulkan1 libegl-dev libgles-dev libegl-mesa0 libgl1-mesa-dri; do dpkg -s "$p" >/dev/null 2>&1 || need="$need $p"; done; [ -z "$need" ] || { apt-get update -q && apt-get install -y -q --no-install-recommends $need; }'
guest 'gcc -O2 -o /tmp/glesprobe /tmp/glesprobe.c -lEGL -lGLESv2'

# zink renders GL through the glibc Turnip Vulkan ICD. No software fallback.
O=$(guest 'cd /tmp && VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/lodos_freedreno_icd.json MESA_LOADER_DRIVER_OVERRIDE=zink GALLIUM_DRIVER=zink EGL_PLATFORM=surfaceless /tmp/glesprobe' 2>&1)
O=${O//$TABLET_SERIAL/<serial>}
echo "$O"

# Record results in the research doc (idempotent: replaces any previous T151 section).
tmp=$(mktemp)
awk '/^## Guest zink GLES \(T151\)$/{skip=1; next} /^## /{skip=0} !skip' "$DOC" > "$tmp"
{
  echo
  echo '## Guest zink GLES (T151)'
  echo
  echo 'Guest: Debian trixie arm64 proot on the tablet. Mesa zink over the glibc Turnip ICD'
  echo '(`VK_ICD_FILENAMES`, `MESA_LOADER_DRIVER_OVERRIDE=zink`, `GALLIUM_DRIVER=zink`, `EGL_PLATFORM=surfaceless`, `/dev/kgsl-3d0` bound).'
  echo
  echo '```text'
  echo "$O"
  echo '```'
} >> "$tmp"
mv "$tmp" "$DOC"
echo "wrote $DOC section"

# T161 GLES fill-rate/draw bench (opt-in: BENCH=1). Same env as the CASE run.
if [ "${BENCH:-0}" = 1 ]; then
  BO=$(guest 'cd /tmp && VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/lodos_freedreno_icd.json MESA_LOADER_DRIVER_OVERRIDE=zink GALLIUM_DRIVER=zink EGL_PLATFORM=surfaceless /tmp/glesprobe --bench 600' 2>&1)
  BO=${BO//$TABLET_SERIAL/<serial>}
  echo "$BO"
  tmp=$(mktemp)
  awk '/^## GLES bench \(T161\)$/{skip=1; next} /^## /{skip=0} !skip' "$DOC" > "$tmp"
  {
    echo
    echo '## GLES bench (T161)'
    echo
    echo 'glesprobe `--bench 600`: 1280x720 RGBA8 FBO, 8 blended fullscreen textured quads/frame, glFinish every 60 frames.'
    echo
    echo '```text'
    echo "$BO"
    echo '```'
  } >> "$tmp"
  mv "$tmp" "$DOC"
  echo "wrote $DOC bench section"
fi
