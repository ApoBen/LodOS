#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Purpose: T680 - open/close desktop apps N rounds in the running desktop; count phoc GPU stalls (kbase timeout) and phoc restarts.
# Usage: scripts/phone-gc-open-loop.sh [ROUNDS=5]   env: APPS="desktop-id:pkill-pattern ..." HOLD=8 (s app stays open)
# Needs: phone, desktop running. Non-destructive (no config wipe, no desktop restart).
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"; cd "$ROOT"
source orch/env.sh >/dev/null 2>&1; source scripts/lib/app-guest.sh
guest() { GT=40 app_guest "$1"; }
N=${1:-5}; HOLD=${HOLD:-8}
APPS=${APPS:-"org.gnome.Console:kgx io.github.kolunmi.Bazaar:bazaar org.gnome.Nautilus:nautilus org.lodos.GameCenter:lodos-gamecenter"}
# Only apps this test opened are closed again: an app that is already running belongs to the user.
MINE=
for a in $APPS; do
  # [x]pattern keeps the search from finding its own shell
  pat=${a#*:}; if [ -n "$(guest "pgrep -f '[${pat:0:1}]${pat:1}'" | tr -dc 0-9)" ]; then echo "SKIP $pat: already open"; else MINE+="$a "; fi
done
APPS=$MINE; [ -n "$APPS" ] || { echo "RESULT: nothing to test, every app is already open"; exit 0; }
cnt() { guest "grep -c '$1' /tmp/lodos-desk/init.log" | tr -dc 0-9; }
t0=$(cnt 'kbase: timeout on'); p0=$(cnt 'lodos-phoc.service (pid=[0-9]*) exited')
t=$t0; p=$p0
for i in $(seq 1 "$N"); do
  for a in $APPS; do
    guest "gtk-launch ${a%%:*} </dev/null >/dev/null 2>&1 &" >/dev/null 2>&1
    sleep "$HOLD"
  done
  for a in $APPS; do pat=${a#*:}; guest "pkill -f '[${pat:0:1}]${pat:1}'" >/dev/null 2>&1; done
  sleep 3
  t=$(cnt 'kbase: timeout on'); p=$(cnt 'lodos-phoc.service (pid=[0-9]*) exited')
  echo "ROUND $i kbase_timeouts=$((t-t0)) phoc_exits=$((p-p0))"
done
echo "RESULT: OPEN_ROUNDS=$N APPS=$(wc -w <<<"$APPS") KBASE_LOST=$((t-t0)) PHOC_EXITS=$((p-p0))"
