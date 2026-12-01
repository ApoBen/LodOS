#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Laptop-parity bench: run the SAME static busybox natively (host) and in the guest (proot)
# and report host_s/guest_s per workload (1.00 = parity).
# usage: scripts/parity-bench.sh <pc|phone|tablet>
# Output: docs/parity/<target>-<YYYYMMDD>.tsv  (metric host_s guest_s ratio)
set -euo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "$ROOT"
export LC_ALL=C

target=${1:?usage: $0 <pc|phone|tablet>}
case $target in pc|phone|tablet) ;; *) echo "bad target '$target' (pc|phone|tablet)" >&2; exit 2;; esac

BENCH=build/parity
mkdir -p "$BENCH"
OUT=docs/parity/$target-$(date +%Y%m%d).tsv
mkdir -p docs/parity

shq() { printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"; }

# workload script text; $1 = busybox path, $2 = workload name. POSIX sh, busybox applets only.
wl() {
  local bb=$1
  case $2 in
    cpu1) printf '"%s" dd if=/dev/zero bs=1M count=256 2>/dev/null | "%s" sha256sum >/dev/null\n' "$bb" "$bb" ;;
    cpuN) printf 'p=$("%s" nproc); i=0; while [ "$i" -lt "$p" ]; do ( "%s" dd if=/dev/zero bs=1M count=256 2>/dev/null | "%s" sha256sum >/dev/null ) & i=$((i+1)); done; wait\n' "$bb" "$bb" "$bb" ;;
    fs)   printf 'd=$("%s" mktemp -d); e=$("%s" mktemp -d); i=0; while [ "$i" -lt 5000 ]; do echo x > "$d/f$i"; i=$((i+1)); done; "%s" tar cf "$d.tar" -C "$d" .; "%s" tar xf "$d.tar" -C "$e"; "%s" rm -rf "$d" "$e" "$d.tar"\n' "$bb" "$bb" "$bb" "$bb" "$bb" ;;
    spawn) printf 'i=0; while [ "$i" -lt 2000 ]; do "%s" true; i=$((i+1)); done\n' "$bb" ;;
  esac
}

HOST_BB=""
GUEST_BB=/usr/bin/busybox

setup_pc() {
  scripts/pc-guest.sh run /bin/sh -c 'command -v busybox >/dev/null 2>&1 || { export DEBIAN_FRONTEND=noninteractive; apt-get update -q && apt-get install -y -q --no-install-recommends busybox-static; }'
  cp -f build/pc-rootfs/usr/bin/busybox "$BENCH/busybox"
  chmod 755 "$BENCH/busybox"
  HOST_BB=$ROOT/$BENCH/busybox
}

setup_phone() {
  source orch/env.sh
  SERIAL=${SERIAL:-${ANDROID_SERIAL:-$(adb get-serialno 2>/dev/null)}}
  L=/data/local/tmp/lodos
  scripts/phone-run.sh 'command -v busybox >/dev/null 2>&1 || { export DEBIAN_FRONTEND=noninteractive; apt-get update -q && apt-get install -y -q --no-install-recommends busybox-static; }'
  adb -s "$SERIAL" shell "mkdir -p $L/bench/tmp && cp $L/rootfs/debian/usr/bin/busybox $L/bench/busybox && chmod 755 $L/bench/busybox" >/dev/null
  HOST_BB=$L/bench/busybox
}

setup_tablet() {
  source scripts/tablet-guest-lib.sh
  lodos_guest_prepare
  guest 'command -v busybox >/dev/null 2>&1 || { export DEBIAN_FRONTEND=noninteractive; apt-get update -q && apt-get install -y -q --no-install-recommends busybox-static; }'
  "${ADB[@]}" shell "mkdir -p $L/bench/tmp && cp $RFS/usr/bin/busybox $L/bench/busybox && chmod 755 $L/bench/busybox" >/dev/null
  HOST_BB=$L/bench/busybox
}

run_host() { # $1 = workload script (uses HOST_BB)
  case $target in
    pc) "$HOST_BB" sh -c "$1" ;;
    phone) adb -s "$SERIAL" shell "TMPDIR=$L/bench/tmp $HOST_BB sh -c $(shq "$1")" ;;
    tablet) "${ADB[@]}" shell "TMPDIR=$L/bench/tmp $HOST_BB sh -c $(shq "$1")" ;;
  esac
}

run_guest() { # $1 = workload script (uses /usr/bin/busybox)
  case $target in
    pc) scripts/pc-guest.sh run "$GUEST_BB" sh -c "$1" ;;
    phone) scripts/phone-run.sh "$GUEST_BB sh -c $(shq "$1")" ;;
    tablet) guest "$GUEST_BB sh -c $(shq "$1")" ;;
  esac
}

timeit() { # $1 = host|guest, $2 = workload; best-of-3 ms on stdout
  local side=$1 w=$2 best=999999999 i=0 t0 t1 ms bb
  bb=$GUEST_BB; [ "$side" = host ] && bb=$HOST_BB
  while [ "$i" -lt 3 ]; do
    t0=$(date +%s%N)
    "run_$side" "$(wl "$bb" "$w")"
    t1=$(date +%s%N)
    ms=$(( (t1 - t0) / 1000000 ))
    [ "$ms" -lt "$best" ] && best=$ms
    i=$((i+1))
  done
  echo "$best"
}

case $target in
  pc) setup_pc ;;
  phone) setup_phone ;;
  tablet) setup_tablet ;;
esac

printf 'metric\thost_s\tguest_s\tratio\n' > "$OUT"
for w in cpu1 cpuN fs spawn; do
  h=$(timeit host "$w")
  g=$(timeit guest "$w")
  awk -v m="$w" -v h="$h" -v g="$g" 'BEGIN {
    printf "%s\t%.3f\t%.3f\t%.2f\n", m, h/1000, g/1000, h/g
  }' | tee -a "$OUT"
done
echo "wrote $OUT" >&2
