#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Purpose: test gnome-shell --nested for T247 coord proof (requires system dbus, elogind, Xwayland)
# Run gnome-shell --nested for T247 coord proof (requires system dbus, elogind, Xwayland)
# Usage: Run inside pc-guest.sh run sh /tmp/gs-nested-test.sh
# Needs: pc (guest dbus, elogind, Xwayland), gnome-shell
# T247 coord proof (runs INSIDE pc guest: scripts/pc-guest.sh run sh /tmp/gs-nested-test.sh): system dbus + elogind + rootful Xwayland + gnome-shell --nested
export XDG_RUNTIME_DIR=${XDG_RUNTIME_DIR:-/run/host-xdg}
L=/tmp/gsn; mkdir -p $L /run/dbus /var/lib/dbus; rm -f /run/dbus/pid /run/dbus/system_bus_socket
grep -qE '^[0-9a-f]{32}$' /etc/machine-id 2>/dev/null || dbus-uuidgen >/etc/machine-id
ln -sf /etc/machine-id /var/lib/dbus/machine-id
sed -e '/<user>messagebus<\/user>/d' -e '/<pidfile>/d' -e 's#<includedir>system.d</includedir>#<includedir>/usr/share/dbus-1/system.d</includedir>#' /usr/share/dbus-1/system.conf >$L/system.conf
dbus-daemon --config-file=$L/system.conf --nofork --nopidfile >$L/sysbus.log 2>&1 &
sleep 1; export DBUS_SYSTEM_BUS_ADDRESS=unix:path=/run/dbus/system_bus_socket
/usr/libexec/elogind >$L/elogind.log 2>&1 &
for _ in $(seq 50); do busctl --system list 2>/dev/null | grep -q login1 && break; sleep 0.1; done; busctl --system list 2>/dev/null | grep -c login1
Xwayland :7 -geometry 412x904 -noreset >$L/xw.log 2>&1 &
sleep 3; export DISPLAY=:7
dbus-run-session -- sh -c 'GSETTINGS_BACKEND=memory gnome-shell --nested --wayland --no-x11 --wayland-display=gs-0 >/tmp/gs.log 2>&1 & sleep 30; xwd -root -silent | convert xwd:- /tmp/gs.png; echo shot; kill %1'
grep -E 'JS ERROR' -A2 /tmp/gs.log | head -8
pkill -x Xwayland; pkill -x elogind; pkill -x dbus-daemon
