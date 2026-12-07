#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# PC (x86_64) rootless Debian trixie guest — mirror of the phone guest for desktop-stack bring-up without phone.
# usage:
#   scripts/pc-guest.sh setup            fetch+extract rootfs, apply guest-setup cfg, install desktop pkgs (idempotent)
#   scripts/pc-guest.sh run <cmd...>     run cmd in guest (default fake root; set GUEST_UID or APP_UID=1000 for non-root)
#   scripts/pc-guest.sh shell            interactive bash in guest
# env: PC_BACKEND=proot|bwrap (default proot if build/proot/x86_64/proot exists or builds, else bwrap)
#      GUEST_UID / APP_UID=0|1000 (default 0; setup always runs as fake root)
#      EXTRA_BINDS='-b host:guest ...' (proot syntax; also accepted for bwrap as host:guest pairs)
#      PKGS overrides package list for setup
# Host $XDG_RUNTIME_DIR is bound to /run/host-xdg; guest gets XDG_RUNTIME_DIR=/run/host-xdg (+WAYLAND_DISPLAY passthrough).
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
RFS=${PC_GUEST_ROOTFS:-$ROOT/build/pc-rootfs}
TARBALL=$ROOT/build/rootfs/debian-trixie-amd64.tar.xz
PROOT=$ROOT/build/proot/x86_64/proot
STATE=$ROOT/build/pc-guest          # proot tmp + /dev/shm backing
PKGS=${PKGS:-"phoc phosh squeekboard foot wayland-utils weston dbus elogind gnome-settings-daemon-common librsvg2-common gnome-text-editor gnome-calculator nautilus gnome-console epiphany-browser loupe firefox-esr libreoffice-writer libreoffice-gtk3 papers file-roller wlrctl xwayland xterm x11-apps python3-minimal python3-gi gir1.2-gtk-4.0 gir1.2-adw-1 gnome-session-bin"}
# D3 systemd-free swap (same as phone scripts/guest-init.sh): elogind Conflicts systemd
INIT_PKGS="sysvinit-core libpam-elogind dbus-x11"
DROP_PKGS="systemd systemd-sysv dbus-user-session libpam-systemd"
log() { echo "[pc-guest] $*" >&2; }

ensure_rootfs() {
  [ -x "$RFS/bin/sh" ] && return 0
  [ -s "$TARBALL" ] || bash scripts/fetch-rootfs.sh amd64
  log "extracting $TARBALL -> $RFS"
  rm -rf "$RFS.part"; mkdir -p "$RFS.part"
  # rootless: no chown, no device nodes (guest /dev is host-bound)
  tar -C "$RFS.part" --no-same-owner --exclude='./dev/*' -xJf "$TARBALL"
  mv "$RFS.part" "$RFS"
}

ensure_proot() {
  [ -x "$PROOT" ] && return 0
  log "building proot x86_64"; bash scripts/build-proot-pc.sh >&2 || return 1
}

backend() {
  if [ -n "${PC_BACKEND:-}" ]; then echo "$PC_BACKEND"; return; fi
  if ensure_proot; then echo proot; else log "proot build failed -> bwrap fallback"; echo bwrap; fi
}

exec_guest() { # args: command argv
  ensure_rootfs
  mkdir -p "$STATE/tmp" "$STATE/shm" "$STATE/empty-xdg"; chmod 1777 "$STATE/shm"
  local xdg=${XDG_RUNTIME_DIR:-}
  [ -n "$xdg" ] && [ -d "$xdg" ] || xdg=$STATE/empty-xdg
  mkdir -p "$RFS/run/host-xdg"

  local uid=${GUEST_UID:-${APP_UID:-0}}
  [[ "$uid" =~ ^[0-9]+$ ]] || { log "invalid GUEST_UID/APP_UID: $uid"; exit 2; }
  local user=root gid=0 home=/root
  local proot_id=(-0)
  if [ "$uid" != 0 ]; then
    local pw
    pw=$(awk -F: -v u="$uid" '$3 == u { print; exit }' "$RFS/etc/passwd")
    [ -n "$pw" ] || { log "guest uid $uid missing from $RFS/etc/passwd -> run scripts/pc-guest.sh setup"; exit 1; }
    IFS=: read -r user _ _ gid _ home _ <<<"$pw"
    [ -n "$home" ] || home="/home/$user"
    mkdir -p "$RFS$home"
    proot_id=(-i "${uid}:${gid}")
  fi

  local guest_env=(HOME="$home" USER="$user" LOGNAME="$user"
    PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
    TERM="${TERM:-xterm}" LANG=C.UTF-8 XDG_RUNTIME_DIR=/run/host-xdg
    MOZ_ENABLE_WAYLAND=1 MOZ_DISABLE_CONTENT_SANDBOX=1
    SAL_USE_VCLPLUGIN="${SAL_USE_VCLPLUGIN:-gtk3}")
  [ -n "${WAYLAND_DISPLAY:-}" ] && guest_env+=(WAYLAND_DISPLAY="$WAYLAND_DISPLAY")
  [ -n "${DISPLAY:-}" ] && guest_env+=(DISPLAY="$DISPLAY")

  local be; be=$(backend)
  case "$be" in
    proot)
      # same flags as phone (scripts/phone-run.sh); /tmp is guest-private (rootfs /tmp)
      PROOT_TMP_DIR=$STATE/tmp exec "$PROOT" "${proot_id[@]}" -r "$RFS" \
        --link2symlink --sysvipc --kill-on-exit \
        -b /dev -b "$STATE/shm:/dev/shm" -b /proc -b /sys -b "$xdg:/run/host-xdg" \
        ${EXTRA_BINDS:-} -w "$home" \
        /usr/bin/env -i "${guest_env[@]}" "$@"
      ;;
    bwrap)
      local extra=() b
      for b in ${EXTRA_BINDS:-}; do [ "$b" = -b ] && continue; extra+=(--bind "${b%%:*}" "${b#*:}"); done
      exec bwrap --unshare-user --uid "$uid" --gid "$gid" --bind "$RFS" / \
        --dev-bind /dev /dev --bind "$STATE/shm" /dev/shm --proc /proc --ro-bind /sys /sys \
        --bind "$xdg" /run/host-xdg "${extra[@]}" --chdir "$home" \
        /usr/bin/env -i "${guest_env[@]}" "$@"
      ;;
    *) log "unknown backend $be"; exit 2;;
  esac
}

setup() {
  export GUEST_UID=0 APP_UID=0
  ensure_rootfs
  # guest-setup.sh logic (cfg part), PC variant: no android groups
  "$0" run /bin/sh -c '
set -e
mkdir -p /etc/apt/apt.conf.d /etc/dpkg/dpkg.cfg.d
printf "%s\n" "APT::Sandbox::User \"root\";" "Acquire::Retries \"3\";" "APT::Install-Recommends \"false\";" > /etc/apt/apt.conf.d/01lodos
printf "%s\n" force-unsafe-io > /etc/dpkg/dpkg.cfg.d/01lodos
if [ -L /etc/resolv.conf ] || ! grep -q "^nameserver" /etc/resolv.conf 2>/dev/null; then
  rm -f /etc/resolv.conf; printf "nameserver 8.8.8.8\nnameserver 1.1.1.1\n" > /etc/resolv.conf
fi
printf "#!/bin/sh\nexit 101\n" > /usr/sbin/policy-rc.d; chmod 755 /usr/sbin/policy-rc.d
echo cfg-ok'
  "$0" run /bin/sh -c "
set -e
missing=''
for p in $PKGS $INIT_PKGS; do dpkg -s \$p 2>/dev/null | grep -q '^Status: install ok installed' || missing=\"\$missing \$p\"; done
if [ -z \"\$missing\" ]; then echo 'pkgs already installed'; exit 0; fi
echo \"installing:\$missing\"
export DEBIAN_FRONTEND=noninteractive
apt-get update -q
drop=''
for p in $DROP_PKGS; do dpkg -s \$p >/dev/null 2>&1 && drop=\"\$drop \${p}-\"; done
apt-get install -y -q --no-install-recommends --allow-remove-essential $INIT_PKGS \$missing \$drop
apt-get clean
"
  # Nautilus pulls in Tracker/TinySPARQL; its background miner is unsupported
  # in this rootless guest. Keep the packages installed, but disable activation.
  "$0" run /bin/sh -c '
for f in /usr/share/dbus-1/services/org.freedesktop.Tracker3*.service /usr/share/dbus-1/services/org.freedesktop.LocalSearch3*.service; do
  if [ -f "$f" ]; then mv "$f" "$f.disabled"; fi
done'
  # systemctl shim (T285/T295): host-side install into the PC rootfs; python3 comes from PKGS. Idempotent.
  bash "$ROOT/scripts/install-systemctl-shim.sh" "$RFS"
  # game-mode wrapper + units (T325): host-side install into the PC rootfs (mirrors scripts/guest-setup.sh).
  install -D -m 755 "$ROOT/scripts/guest/lodos-game-run" "$RFS/usr/local/bin/lodos-game-run"
  install -D -m 644 "$ROOT/scripts/guest/lodos-game.target" "$RFS/etc/systemd/system/lodos-game.target"
  install -D -m 644 "$ROOT/scripts/guest/lodos-game.service" "$RFS/etc/systemd/system/lodos-game.service"
  mkdir -p "$RFS/etc/systemd/system/lodos-game.target.wants"
  ln -sfn /etc/systemd/system/lodos-game.service "$RFS/etc/systemd/system/lodos-game.target.wants/lodos-game.service"
  bash "$ROOT/scripts/install-gamecenter.sh" "$RFS"
  bash "$ROOT/scripts/install-sudo-shim.sh" "$RFS"
  printf 'lodos\n' > "$RFS/etc/hostname"
  # T344: non-root guest user (uid/gid 1000) for desktop sessions/apps; setup/apt keeps fake root.
  "$0" run /bin/sh -c '
set -e
if ! getent group 1000 >/dev/null 2>&1; then
  groupadd -g 1000 lodos
fi
if ! getent passwd 1000 >/dev/null 2>&1; then
  useradd -M -u 1000 -g 1000 -d /home/lodos -s /bin/bash -c "LodOS User" lodos
fi
mkdir -p /home/lodos
chmod 755 /home/lodos
cp -n /etc/skel/.[!.]* /home/lodos/ 2>/dev/null || true'
  # Debian ships phosh as /usr/libexec/phosh (not in PATH) -> expose it
  # PATH-level `sh` -> bash (POSIX mode): dash `command -v a b c` only resolves the 1st arg (breaks multi-arg
  # lookups e.g. orch/accept/T036.sh). /bin/sh stays dash, so #!/bin/sh system scripts are unaffected.
  "$0" run /bin/sh -c '[ -x /usr/libexec/phosh ] && ln -sf /usr/libexec/phosh /usr/local/bin/phosh; ln -sf /bin/bash /usr/local/bin/sh; sh -c "command -v phoc phosh foot wayland-info"'
  "$0" run /bin/sh -c 'dpkg-query -W -f="\${Package} \${Version}\n" '"$PKGS"
}

cmd=${1:-}; shift || true
case "$cmd" in
  run)   [ $# -gt 0 ] || { echo "usage: $0 run <cmd...>" >&2; exit 2; }; exec_guest "$@";;
  shell) exec_guest /bin/bash -l;;
  setup) setup;;
  *) sed -n '2,10p' "$0" >&2; exit 2;;
esac
