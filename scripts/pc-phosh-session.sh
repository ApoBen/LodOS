#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Purpose: test (PC x86_64 trixie, proot -0) phosh session payload, run by scripts/pc-desktop.sh phosh.
# Guest phosh session payload for proot (sysvinit-less, no shims)
# Usage: Invoked by scripts/pc-desktop.sh phosh; env: WAYLAND_DISPLAY, XDG_RUNTIME_DIR, WLR_*
# Needs: pc (guest), net (optional for services)
# Guest-side (PC x86_64 trixie, proot -0) phosh session payload, run by scripts/pc-desktop.sh phosh.
# D3 sysvinit-less bring-up (T021 learnings, PC variant: path AF_UNIX sockets work, netlink ok -> no LD_PRELOAD shims):
#   system dbus (stock system.conf minus <user>/pidfile) -> elogind -> dbus-run-session phoc -E phosh.
# Daemons stay children of this shell (no --fork/daemonize) so proot --kill-on-exit / pgid kill reaps them.
# env in: WAYLAND_DISPLAY (host lodos-wl socket name), XDG_RUNTIME_DIR, WLR_* ; arg1: phoc ini path
set -u
INI=${1:-/tmp/lodos-desk-phoc.ini}
L=/tmp/lodos-desk
mkdir -p $L /run/dbus /run/systemd/inhibit /var/lib/dbus
rm -f /run/dbus/system_bus_socket /run/dbus/pid
# rootfs ships machine-id "uninitialized" -> gio/dbus refuse it
grep -qE '^[0-9a-f]{32}$' /etc/machine-id 2>/dev/null || dbus-uuidgen >/etc/machine-id
ln -sf /etc/machine-id /var/lib/dbus/machine-id

sed -e '/<user>messagebus<\/user>/d' -e '/<pidfile>/d' \
    -e 's#<includedir>system.d</includedir>#<includedir>/usr/share/dbus-1/system.d</includedir>#' \
    /usr/share/dbus-1/system.conf >$L/system.conf
dbus-daemon --config-file=$L/system.conf --nofork --nopidfile >$L/sysbus.log 2>&1 &
for _ in $(seq 50); do [ -S /run/dbus/system_bus_socket ] && break; sleep 0.1; done
if [ -S /run/dbus/system_bus_socket ]; then echo "LODOS system-bus ok"; else echo "LODOS system-bus FAIL"; cat $L/sysbus.log; fi
export DBUS_SYSTEM_BUS_ADDRESS=unix:path=/run/dbus/system_bus_socket

/usr/libexec/elogind >$L/elogind.log 2>&1 &
for _ in $(seq 50); do busctl --system list 2>/dev/null | grep -q org.freedesktop.login1 && break; sleep 0.1; done
if busctl --system list 2>/dev/null | grep -q org.freedesktop.login1; then echo "LODOS login1 ok"
else echo "LODOS login1 FAIL"; cat $L/elogind.log; fi

# T042 phosh-home: lockscreen auth always succeeds (PAM service 'phosh' -> pam_permit); guest-only dev setting
if [ "${LODOS_PHOSH_NOAUTH:-0}" = 1 ]; then
  printf 'auth sufficient pam_permit.so\naccount sufficient pam_permit.so\n' >/etc/pam.d/phosh
fi

export GSETTINGS_BACKEND=memory XDG_CURRENT_DESKTOP=Phosh:GNOME XDG_SESSION_TYPE=wayland XDG_SESSION_DESKTOP=phosh
# T329: fast GTK4/GLib startup on software-rendered sessions (override via LODOS_GSK_RENDERER)
export GSK_RENDERER=${LODOS_GSK_RENDERER:-cairo} GTK_A11Y=none NO_AT_BRIDGE=1 GIO_USE_VFS=local
# WebKitGTK's sandbox cannot start under the rootless proot guest.
export WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS=1
# T350: Firefox content sandbox crashes (SIGSEGV) under proot; force native Wayland + LibreOffice GTK3 VCL.
export MOZ_ENABLE_WAYLAND=1 MOZ_DISABLE_CONTENT_SANDBOX=1 SAL_USE_VCLPLUGIN=${SAL_USE_VCLPLUGIN:-gtk3}
echo "LODOS starting phoc -E phosh"
# T308: LODOS_DBUS_MONITOR=<file> records every session-bus message (systemd1 calls) for docs/research/systemd1-shim-consumers.md
MON=
[ -n "${LODOS_DBUS_MONITOR:-}" ] && MON="dbus-monitor --session >$LODOS_DBUS_MONITOR 2>&1 & sleep 0.5;"
# T308: LODOS_GNOME_SESSION=1 starts phosh via gnome-session (as the stock phosh-session does) so its systemd1 calls reach the shim
CLIENT=/usr/libexec/phosh
[ "${LODOS_GNOME_SESSION:-0}" = 1 ] && CLIENT="bash -lc 'exec gnome-session --disable-acceleration-check --session=phosh'"
[ -n "${LODOS_SESSION_CLIENT:-}" ] && CLIENT="$LODOS_SESSION_CLIENT"
dbus-run-session -- sh -c "$MON exec phoc -C \"\$1\" -E \"\$2\"" sh "$INI" "$CLIENT" 2>&1
echo "LODOS phoc exited rc=$?"
echo "== elogind =="; cat $L/elogind.log; echo "== sysbus =="; cat $L/sysbus.log
