#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Slim a copy of a Debian guest rootfs using Debian dpkg path-exclude, localepurge,
# apt autoremove, dev/build/cache/unused-GPU pruning, and zstd -19 --long compression,
# then smoke-test core desktop apps + apt inside the slimmed copy via pc-guest.sh/proot.
# usage: scripts/rootfs-slim.sh <rootfs_dir>
#        scripts/rootfs-slim.sh --in-place <live_root>   (T452: run inside the guest with '/';
#          purge/exclude/cache steps only: no copy, no zstd archive, no PC smoke, GPU drivers kept)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
IN_PLACE=0
if [ "${1:-}" = "--in-place" ]; then IN_PLACE=1; shift; fi
if [ $# -ne 1 ]; then
  echo "usage: $0 [--in-place] <rootfs_dir>" >&2
  exit 2
fi

SRC=${1%/}
[ -x "$SRC/bin/sh" ] && [ -r "$SRC/var/lib/dpkg/status" ] || {
  echo "invalid rootfs dir: $SRC" >&2
  exit 1
}
if [ "$IN_PLACE" = 0 ]; then command -v zstd >/dev/null 2>&1 || { echo "zstd required on host" >&2; exit 1; }; fi

SIZE_BEFORE_MB=$( (du -sm "${SRC:-/}" 2>/dev/null || true) | awk '{print $1}' )

if [ "$IN_PLACE" = 1 ]; then
  # Already inside the guest: operate on the live tree, run commands directly.
  WORK="$SRC"
  guest_run() { SLIM_GPU_PRUNE=0 /bin/sh -e -c "$1"; }
else
mkdir -p "$ROOT/build"
WORK=$(mktemp -d "$ROOT/build/.rootfs-slim.XXXXXX")
ARCHIVE="$WORK.tar.zst"
cleanup() {
  chmod -R u+rwx "$WORK/tmp" 2>/dev/null || true
  rm -rf "$WORK" "$ARCHIVE"
}
trap cleanup EXIT INT TERM

# Work on a copy; skip runtime/scratch trees that may hold mode-000 host entries (e.g. /tmp/lodos-gpu).
tar -C "$SRC" --exclude='./tmp/*' --exclude='./run/*' --exclude='./dev/*' --exclude='./proc/*' --exclude='./sys/*' -cf - . | tar -C "$WORK" -xf -
mkdir -p "$WORK/tmp" "$WORK/run" "$WORK/dev" "$WORK/proc" "$WORK/sys"
chmod 1777 "$WORK/tmp"

# Restore passwd/group from dpkg backup inside the copy if bwrap left only root+nfsnobody.
if grep -q '^nfsnobody:' "$WORK/etc/passwd" 2>/dev/null \
   && ! grep -q '^messagebus:' "$WORK/etc/group" 2>/dev/null \
   && [ -s "$WORK/etc/passwd-" ] && [ -s "$WORK/etc/group-" ]; then
  cp -f "$WORK/etc/passwd-" "$WORK/etc/passwd"
  cp -f "$WORK/etc/group-" "$WORK/etc/group"
  chmod 644 "$WORK/etc/passwd" "$WORK/etc/group"
fi

guest_run() {
  PC_BACKEND=proot PC_GUEST_ROOTFS="$WORK" bash "$ROOT/scripts/pc-guest.sh" run /bin/sh -e -c "$1"
}
fi

guest_run '
  export DEBIAN_FRONTEND=noninteractive
  mkdir -p /etc/apt/apt.conf.d /etc/dpkg/dpkg.cfg.d
  printf "%s\n" "APT::Sandbox::User \"root\";" "Acquire::Retries \"3\";" "APT::Install-Recommends \"false\";" > /etc/apt/apt.conf.d/01lodos
  printf "%s\n" force-unsafe-io > /etc/dpkg/dpkg.cfg.d/01lodos
  if [ -L /etc/resolv.conf ] || ! grep -q "^nameserver" /etc/resolv.conf 2>/dev/null; then
    rm -f /etc/resolv.conf; printf "nameserver 8.8.8.8\nnameserver 1.1.1.1\n" > /etc/resolv.conf
  fi
  printf "#!/bin/sh\nexit 101\n" > /usr/sbin/policy-rc.d; chmod 755 /usr/sbin/policy-rc.d

  dev_build=$(dpkg-query -Wf "\${Package} \${Status}\n" | awk "/install ok installed$/ { print \$1 }" \
    | grep -E "^(.*-(dev|dbg|dbgsym|cross)|build-essential|crossbuild-essential.*|dpkg-dev|meson|ninja-build|cmake.*|autoconf|automake|libtool|m4|flex|bison|pkg-config|pkgconf.*|gcc.*|g\+\+.*|cpp.*|binutils.*|llvm-.*|clang.*|libclang.*|spirv-tools|glslang-tools|git|git-man|gdb.*|strace|valgrind|flatpak|vim|vim-runtime|vim-common)$" \
    | grep -vE "^(libgcc-s1|gcc-.*-base|cpp|libclang-cpp.*|libllvm[0-9]+)$" \
    | sort -u | tr "\n" " " || true)
  [ -z "$dev_build" ] || apt-get purge -y -q $dev_build >/dev/null

  native_arch=$(dpkg --print-architecture)
  foreign_pkgs=$(dpkg-query -Wf "\${Package}:\${Architecture} \${Status}\n" \
    | awk -v na="$native_arch" "/install ok installed$/ { split(\$1,a,\":\"); if (a[2] != \"all\" && a[2] != na) print \$1 }" \
    | sort -u | tr "\n" " " || true)
  [ -z "$foreign_pkgs" ] || apt-get purge -y -q --allow-remove-essential $foreign_pkgs >/dev/null
  for a in $(dpkg --print-foreign-architectures); do dpkg --remove-architecture "$a" || true; done

  apt-get autoremove --purge -y -q >/dev/null

  cat > /etc/locale.nopurge <<EOF
MANDELETE
DONTBOTHERNEWLOCALE
SHOWFREEDSPACE
en
en_US
en_US.UTF-8
tr
tr_TR
tr_TR.UTF-8
EOF
  debconf-set-selections <<EOF
localepurge localepurge/nopurge multiselect en, en_US, en_US.UTF-8, tr, tr_TR, tr_TR.UTF-8
localepurge localepurge/mandelete boolean true
localepurge localepurge/dontbothernew boolean true
localepurge localepurge/showfreedspace boolean false
localepurge localepurge/use-dpkg-feature boolean false
EOF
  if apt-get update -qq && apt-get install -y -q --no-install-recommends localepurge >/dev/null; then
    localepurge >/dev/null || true
  fi

  PROTECTED="^(phoc|phosh|nautilus|mousepad|micro|gnome-control-center|gnome-console|firefox-esr|squeekboard|xwayland|xterm|x11-apps|weston|pulseaudio|pipewire|dbus|elogind|sysvinit-core|python3-minimal|python3-gi|gir1.2-gtk-4.0|gir1.2-adw-1|libadwaita-1-0|libgtk-4-1|libreoffice-writer|papers|file-roller|loupe|libegl1|libgl1|libvulkan1|mesa-libgallium|adwaita-icon-theme|hicolor-icon-theme|librsvg2-common)$"
  # In-place (phone) keeps all GPU drivers: Mali/PanVK and /opt/mesa-lodos are in use.
  if [ "${SLIM_GPU_PRUNE:-1}" = 1 ]; then
  for p in mesa-vulkan-drivers mesa-va-drivers mesa-vdpau-drivers va-driver-all vdpau-driver-all \
           intel-media-va-driver i965-va-driver libvdpau1 libva-drm2 libdrm-intel1 libdrm-amdgpu1 \
           libdrm-radeon1 libdrm-nouveau2 libdrm-etnaviv1 libdrm-tegra0; do
    if dpkg -s "$p" 2>/dev/null | grep -q "^Status: install ok installed"; then
      rem=$(apt-get -s purge "$p" 2>/dev/null | awk "/^(Purg|Remv) /{print \$2}" | cut -d: -f1)
      bad=$(printf "%s\n" "$rem" | grep -E "$PROTECTED" || true)
      if [ -z "$bad" ]; then
        apt-get purge -y -q "$p" >/dev/null
      fi
    fi
  done
  fi
  apt-get autoremove --purge -y -q >/dev/null
  apt-get clean
'

# Standard Debian slim dpkg path-exclude rules (keeping copyright + en/tr/C locales).
mkdir -p "$WORK/etc/dpkg/dpkg.cfg.d"
cat > "$WORK/etc/dpkg/dpkg.cfg.d/01-lodos-slim" <<'EOF'
path-exclude=/usr/share/doc/*
path-include=/usr/share/doc/*/copyright
path-exclude=/usr/share/man/*
path-exclude=/usr/share/groff/*
path-exclude=/usr/share/info/*
path-exclude=/usr/share/lintian/*
path-exclude=/usr/share/linda/*
path-exclude=/usr/share/help/*
path-include=/usr/share/help/C/*
path-include=/usr/share/help/en*/*
path-include=/usr/share/help/tr*/*
path-exclude=/usr/share/locale/*
path-include=/usr/share/locale/en*
path-include=/usr/share/locale/tr*
path-include=/usr/share/locale/C*
path-include=/usr/share/locale/locale.alias
EOF

find "$WORK/usr/share/doc" -mindepth 2 ! -name 'copyright' -delete 2>/dev/null || true
find "$WORK/usr/share/doc" -depth -type d -empty -delete 2>/dev/null || true
for d in usr/share/man usr/share/info usr/share/groff usr/share/lintian usr/share/linda; do
  [ -d "$WORK/$d" ] && find "$WORK/$d" -mindepth 1 -delete
done
if [ -d "$WORK/usr/share/locale" ]; then
  find "$WORK/usr/share/locale" -mindepth 1 -maxdepth 1 \
    ! -name 'en*' ! -name 'tr*' ! -name 'C*' ! -name 'locale.alias' -exec rm -rf -- {} +
fi
if [ -d "$WORK/usr/share/help" ]; then
  find "$WORK/usr/share/help" -mindepth 1 -maxdepth 1 \
    ! -name 'C' ! -name 'en*' ! -name 'tr*' -exec rm -rf -- {} +
fi
if [ -d "$WORK/usr/share/i18n/locales" ]; then
  find "$WORK/usr/share/i18n/locales" -type f \
    ! -name 'en_US' ! -name 'tr_TR' ! -name 'C' ! -name 'i18n*' ! -name 'iso14651_t1*' ! -name 'translit_*' -delete
fi

# Remove unused desktop GPU DRI symlinks and Vulkan ICD manifests not used on Mali/Adreno/SW.
if [ "$IN_PLACE" = 0 ]; then
for drv in crocus_dri.so d3d12_dri.so i915_dri.so iris_dri.so nouveau_dri.so r300_dri.so r600_dri.so radeonsi_dri.so virtio_gpu_dri.so vmwgfx_dri.so; do
  rm -f "$WORK"/usr/lib/*/dri/"$drv"
done
rmdir "$WORK"/usr/lib/*/dri/intel-vaapi-driver 2>/dev/null || true
for icd in intel_icd intel_hasvk_icd radeon_icd nouveau_icd broadcom_icd panfrost_icd freedreno_icd virtio_icd; do
  rm -f "$WORK"/usr/share/vulkan/icd.d/${icd}*.json
done
fi

rm -rf "$WORK/var/lib/apt/lists/"* "$WORK/var/cache/apt/"* \
       "$WORK/root/.local/share/flatpak" "$WORK/root/.cache/"* "$WORK/home/"*/.cache/* \
       "$WORK/tmp/"* "$WORK/var/tmp/"* "$WORK/var/log/"*.log "$WORK/var/log/apt/"*
mkdir -p "$WORK/var/lib/apt/lists/partial" "$WORK/var/cache/apt/archives/partial"
if [ "$IN_PLACE" = 1 ]; then
  SIZE_AFTER_MB=$(du -sm "$WORK" 2>/dev/null | awk '{print $1}')
  echo "SIZE_BEFORE_MB=$SIZE_BEFORE_MB"
  echo "SIZE_AFTER_MB=$SIZE_AFTER_MB"
  exit 0
fi
bash "$ROOT/scripts/install-sudo-shim.sh" "$WORK"
bash "$ROOT/scripts/install-gamecenter.sh" "$WORK"
printf 'lodos\n' > "$WORK/etc/hostname"

SIZE_AFTER_MB=$(du -sm "$WORK" | awk '{print $1}')

tar --sort=name --owner=0 --group=0 --numeric-owner -C "$WORK" -cf - . \
  | zstd -19 --long -T0 -q -o "$ARCHIVE"
ARCHIVE_BYTES=$(stat -c %s "$ARCHIVE")
ARCHIVE_MB=$(( (ARCHIVE_BYTES + 524288) / 1048576 ))

guest_run '
  mkdir -p /tmp/smoke-xdg && chmod 700 /tmp/smoke-xdg
  printf "[core]\nxwayland=false\n" > /tmp/smoke-phoc.ini
  XDG_RUNTIME_DIR=/tmp/smoke-xdg WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1 \
    dbus-run-session -- phoc -C /tmp/smoke-phoc.ini -E "nautilus --version" >/tmp/nautilus.out 2>&1
  grep -q "GNOME nautilus" /tmp/nautilus.out
  gnome-text-editor --version >/dev/null
  phosh --version >/dev/null
  python3 -c 1
  apt-get check >/dev/null
  rm -rf /tmp/smoke-xdg /tmp/smoke-phoc.ini /tmp/nautilus.out
'

echo "SIZE_BEFORE_MB=$SIZE_BEFORE_MB"
echo "SIZE_AFTER_MB=$SIZE_AFTER_MB"
echo "ARCHIVE_MB=$ARCHIVE_MB"
echo "SMOKE_OK=1"
