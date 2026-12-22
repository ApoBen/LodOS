#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# What the app's install steps do when the network goes away (PC, proot). Two cases at the same time:
#   cut:   connections close 20 MB into the desktop packages; then again with network; then the apps step without network
#   stall: connections stay open but silent (weak mobile signal); how long until the step reports it
# Usage: scripts/pc-install-netloss-test.sh   (first: scripts/pc-clean-install-test.sh --keep, for the exported steps)
# Prints NETLOSS lines; rc=124 = the step still had not given up after 60 s. Takes 2-3 min (the cut case is a sequence), needs network and 3 GB.
# Needs: pc
set -euo pipefail
cd "$(dirname "$0")/.."
STEPS=$PWD/build/clean-install/steps; X=$PWD/build/target-clean-install/x86_64-unknown-linux-gnu/release/lodos-rootfs
[[ -f $STEPS/1-desktop.sh && -x $X ]] || { echo "run scripts/pc-clean-install-test.sh --keep first" >&2; exit 2; }
W=$(mktemp -d "$PWD/build/netloss.XXXXXX"); PIDS=()
cleanup() { trap - EXIT; kill "${PIDS[@]}" 2>/dev/null || true; wait 2>/dev/null || true; chmod -R u+rwX "$W"; mkdir -p build/netloss-logs; cp "$W"/*.log build/netloss-logs/ 2>/dev/null || true; rm -rf "$W"; }
trap cleanup EXIT

case_run() {
  local name=$1 mode=$2 R=$W/$1
  PX= # global in this subshell: the trap runs after the function has returned
  trap '[[ -z "$PX" ]] || kill "$PX" 2>/dev/null || true' EXIT
  proxy() { # <bytes>
    [[ -z "$PX" ]] || kill "$PX" 2>/dev/null || true
    rm -f "$W/$name.port"; echo 0 > "$W/$name.count"
    python3 scripts/lib/cut-proxy.py "$W/$name.port" "$1" "$mode" "$W/$name.count" 2>/dev/null & PX=$!
    for _ in $(seq 50); do [[ -s "$W/$name.port" ]] && break; sleep 0.1; done
    printf 'Acquire::http::Proxy "http://127.0.0.1:%s";\nAcquire::https::Proxy "http://127.0.0.1:%s";\n' "$(<"$W/$name.port")" "$(<"$W/$name.port")" > "$R/etc/apt/apt.conf.d/99netloss"
  }
  step() { # <script> <label> <limit s>
    local t0=$SECONDS rc=0
    PC_BACKEND=proot PC_GUEST_ROOTFS=$R timeout -k 5 "$3" bash scripts/pc-guest.sh run /bin/sh -c "$(cat "$STEPS/$1")" > "$W/$name-$2.log" 2>&1 || rc=$?
    echo "NETLOSS case=$name step=$2 rc=$rc s=$((SECONDS - t0)) MB=$(($(<"$W/$name.count") / 1000000))"
  }
  "$X" extract build/release/debian-trixie-x86_64.tar.gz "$R" > "$W/$name-extract.log" 2>&1
  proxy -1; step 0-setup.sh setup 60
  proxy 20000000
  if [[ $mode == stall ]]; then step 1-desktop.sh desktop-stalled 60; return; fi
  step 1-desktop.sh desktop-lost 60
  proxy -1; step 1-desktop.sh desktop-again 240
  proxy 0; step 2-apps.optional.sh apps-lost 60
  for f in usr/bin/phoc usr/libexec/phosh usr/bin/squeekboard usr/bin/nautilus; do echo "NETLOSS case=$name file=$f $([[ -e $R/$f || -L $R/$f ]] && echo present || echo MISSING)"; done
}
( case_run cut cut ) & PIDS+=($!)
( case_run stall stall ) & PIDS+=($!)
wait "${PIDS[@]}"
