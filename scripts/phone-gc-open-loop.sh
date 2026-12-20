#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Purpose: T680 - open/close Game Center N times in the running desktop; count GPU starvation (kbase timeout) and phoc restarts.
# Usage: scripts/phone-gc-open-loop.sh [N=10]   Needs: phone, desktop running. Non-destructive (no config wipe, no desktop restart).
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"; cd "$ROOT"
source orch/env.sh >/dev/null 2>&1; source scripts/lib/app-guest.sh; guest() { GT=40 app_guest "$1"; }
N=${1:-10}
cnt() { guest "grep -c '$1' /tmp/lodos-desk/init.log" | tr -dc 0-9; }
t0=$(cnt 'kbase: timeout on'); p0=$(cnt 'lodos-phoc.service (pid=[0-9]*) exited')
for i in $(seq 1 "$N"); do
  guest "gtk-launch org.lodos.GameCenter </dev/null >/dev/null 2>&1 &" >/dev/null 2>&1
  sleep 12
  guest "pkill -f lodos-gamecenter" >/dev/null 2>&1
  sleep 3
  t=$(cnt 'kbase: timeout on'); p=$(cnt 'lodos-phoc.service (pid=[0-9]*) exited')
  echo "ITER $i kbase_timeouts=$((t-t0)) phoc_exits=$((p-p0))"
done
echo "RESULT: GC_OPEN_LOOP=$N KBASE_LOST=$((t-t0)) PHOC_EXITS=$((p-p0))"
