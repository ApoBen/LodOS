#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Purpose: test phosh session with systemd1 shim installed (T308)
# Test phosh session with systemd1 shim installed (T308)
# Usage: bash scripts/pc-systemd-shim-session.sh
# Needs: pc (guest phosh), net (optional for dbus activation)
# T308: phosh session on the PC guest with the systemd1 shim installed the way SystemdUserShim.kt installs it
# (static x86_64 musl build, dbus-activated org.freedesktop.systemd1 service). Runs the existing
# scripts/pc-desktop.sh shim-phosh mode (lodos-wl headless + nested phoc + phosh), with shim DEBUG logging
# and a session-bus dbus-monitor. out:
#   build/T308-shim-phosh.log      guest stderr (shim DEBUG, dbus activation, phoc/phosh); copied to
#                                  build/systemd-shim-session.log
#   build/T308-dbus-monitor.log    every session-bus message (systemd1 method calls)
#   docs/screens/T308-shim-phosh.png
# PASS = phosh session comes up AND the shim handled >=1 systemd1 call (shim log). Prints SHIM_SESSION=PASS|FAIL.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT" || exit 1
RFS=$ROOT/build/pc-rootfs
SRV=org.freedesktop.systemd1.service
LOG=$ROOT/build/T308-shim-phosh.log
MON=$ROOT/build/T308-dbus-monitor.log
log() { echo "[pc-systemd-shim-session] $*" >&2; }
fail() { log "$*"; echo "SHIM_SESSION=FAIL"; exit 1; }

[ -x "$RFS/usr/bin/phoc" ] || fail "guest missing phoc -> run scripts/pc-guest.sh setup"
ARCH=x86_64 bash scripts/build-systemd-shim.sh >&2 || fail "shim build failed"

# install exactly as android/.../guest/SystemdUserShim.kt does (service file content: SERVICE_FILE)
install -D -m 755 build/systemd-user-shim-x86_64 "$RFS/usr/local/bin/systemd-user-shim"
mkdir -p "$RFS/usr/share/dbus-1/services"
printf '[D-BUS Service]\nName=org.freedesktop.systemd1\nExec=/usr/local/bin/systemd-user-shim\n' \
  >"$RFS/usr/share/dbus-1/services/$SRV"
rm -f "$RFS/tmp/lodos-desk/dbus-monitor.log"

LODOS_DBUS_MONITOR=/tmp/lodos-desk/dbus-monitor.log \
LODOS_GUEST_RUST_LOG='systemd_user_shim=debug,zbus=info' \
  LODOS_GNOME_SESSION=1 \
  timeout 500 bash scripts/pc-desktop.sh shim-phosh >"$ROOT/build/T308-pc-desktop.out" 2>&1
rc=$?
cp -f "$RFS/tmp/lodos-desk/dbus-monitor.log" "$MON" 2>/dev/null || : >"$MON"
[ -s "$LOG" ] || cp -f "$ROOT/build/pc-desktop/guest.log" "$LOG" 2>/dev/null || : >"$LOG"
cp -f "$LOG" "$ROOT/build/systemd-shim-session.log"
log "pc-desktop rc=$rc (log $LOG, monitor $MON)"
[ "$rc" -eq 0 ] || { tail -20 "$ROOT/build/T308-pc-desktop.out" >&2; fail "phosh session did not come up (rc=$rc)"; }
[ -s docs/screens/T308-shim-phosh.png ] || fail "no screenshot"

# shim evidence: request-handling lines from the DEBUG log (info! on each Manager method call)
CALLS=$(grep -c ' called' "$LOG" || true)
ACT=$(grep -c 'Activation plan\|Starting service' "$LOG" || true)
MSGS=$(grep -c 'destination=org.freedesktop.systemd1' "$MON" || true)
log "phosh-session shim request lines=$CALLS activation lines=$ACT systemd1 method_call msgs=$MSGS"

# separate probe (NOT counted in the verdict): does the dbus-activated shim answer on a fresh guest session bus?
PROBE=$(bash scripts/pc-guest.sh run /bin/sh -c 'dbus-run-session -- busctl --user call org.freedesktop.systemd1 \
  /org/freedesktop/systemd1 org.freedesktop.systemd1.Manager GetUnit s nope.service 2>&1' 2>&1 || true)
echo "$PROBE" >"$ROOT/build/T308-probe.log"
if grep -q 'not loaded' <<<"$PROBE"; then echo "SHIM_PROBE=PASS (activated; GetUnit(nope.service) -> NoSuchUnit 'not loaded')"; else echo "SHIM_PROBE=FAIL $(head -c 300 <<<"$PROBE")"; fi

if [ "${CALLS:-0}" -ge 1 ]; then echo "SHIM_SESSION=PASS calls=$CALLS msgs=$MSGS"
else echo "SHIM_SESSION=FAIL phosh made no systemd1 call (shim calls=$CALLS, systemd1 msgs=$MSGS; gnome-session absent in guest)"; exit 1; fi
