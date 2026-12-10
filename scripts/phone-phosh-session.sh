#!/bin/sh
# Phone guest session payload. Host lodos-wl is exposed via /run/host-xdg.
# Usage: sourced as guest script (set -eu required)
# Needs: phosh, elogind shim, dbus, lodos-wl host socket, optional PanVK for GPU render

# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
set -eu
R=/tmp/lodos-phone-desk
mkdir -p "$R" /run/dbus /run/systemd/inhibit /var/lib/dbus
rm -f /run/dbus/pid
export DBUS_SYSTEM_BUS_ADDRESS=unix:abstract=/run/dbus/system_bus_socket
export LODOS_U2A_PREFIX=/run/host-xdg:/run/systemd

dbus-daemon --system --nofork --nopidfile >"$R/system-bus.log" 2>&1 &
DBUS_PID=$!
cleanup() {
  kill "$PHOC_PID" "$ELOGIND_PID" "$DBUS_PID" 2>/dev/null || true
  wait 2>/dev/null || true
}
PHOC_PID=; ELOGIND_PID=
trap cleanup EXIT INT TERM
for _ in $(seq 1 100); do
  [ -S /run/dbus/system_bus_socket ] || sleep 0.1
  busctl --system list >/dev/null 2>&1 && break
done
LD_PRELOAD=/usr/local/lib/lodos/libelogind_shim.so:/usr/local/lib/lodos/libunix2abstract.so \
  /usr/libexec/elogind >"$R/elogind.log" 2>&1 &
ELOGIND_PID=$!
for _ in $(seq 1 100); do
  busctl --system list 2>/dev/null | grep -q org.freedesktop.login1 && break
  sleep 0.1
done
export XDG_RUNTIME_DIR=/run/host-xdg
export GSETTINGS_BACKEND=memory XDG_CURRENT_DESKTOP=Phosh:GNOME XDG_SESSION_TYPE=wayland XDG_SESSION_DESKTOP=phosh
export WAYLAND_DISPLAY=lodos-wl
unset WLR_WAYLAND_DISPLAY
export WLR_BACKENDS=wayland WLR_RENDERER=pixman WLR_NO_HARDWARE_CURSORS=1
export GTK_A11Y=none NO_AT_BRIDGE=1 GIO_USE_VFS=local GDK_DEBUG=no-portals GTK_USE_PORTAL=0 GSK_RENDERER=${LODOS_GSK_RENDERER:-cairo}
# T339 Plan B sw-WSI: PanVK GPU render + wl_shm present (no bo_export/dmabuf). Disable with LODOS_PANVK_SW_WSI=0.
if [ "${LODOS_PANVK_SW_WSI:-1}" != 0 ] && [ -r /opt/lodos-gpu/panvk/panfrost_icd.aarch64.json ] && [ -r /dev/mali0 ]; then
  export VK_ICD_FILENAMES=/opt/lodos-gpu/panvk/panfrost_icd.aarch64.json
  export MESA_VK_WSI_DEBUG=sw GALLIUM_DRIVER=zink MESA_LOADER_DRIVER_OVERRIDE=zink
  export MESA_GLES_VERSION_OVERRIDE=3.0 GDK_GL=gles
  if [ -r /opt/mesa-lodos/lib/libEGL.so.1 ]; then
    export LIBGL_KOPPER_DRI2=1 LIBGL_DRIVERS_PATH=/opt/mesa-lodos/lib
    export LD_LIBRARY_PATH="/opt/mesa-lodos/lib:${LD_LIBRARY_PATH:-/usr/lib/aarch64-linux-gnu}"
  fi
  [ -n "${LODOS_GSK_RENDERER:-}" ] || export GSK_RENDERER=ngl
fi
export LD_PRELOAD=/usr/local/lib/lodos/libunix2abstract.so
echo "PHONE_PHOSH_START $(date +%s)"
dbus-run-session -- phoc -C /tmp/lodos-phone-phoc.ini -E /usr/libexec/phosh >"$R/phoc-phosh.log" 2>&1 &
PHOC_PID=$!
wait "$PHOC_PID"
