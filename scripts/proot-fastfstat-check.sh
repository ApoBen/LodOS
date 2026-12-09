#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Measure PROOT_FAST_FSTAT directory visibility and startup impact.
# Usage: scripts/proot-fastfstat-check.sh (no args; builds proot + uses build/pc-rootfs)
# Needs: pc
set -euo pipefail
export LC_ALL=C

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
RFS="$ROOT/build/pc-rootfs"
PROOT="$ROOT/build/proot/x86_64/proot"

if [ ! -x "$PROOT" ]; then
  bash "$ROOT/scripts/build-proot-pc.sh" >&2
fi
[ -x "$PROOT" ] || { echo "missing proot: $PROOT" >&2; exit 1; }
[ -x "$RFS/bin/sh" ] || { echo "missing rootfs: $RFS" >&2; exit 1; }

WORK="$(mktemp -d "${TMPDIR:-/tmp}/lodos-fastfstat.XXXXXX")"
GUEST_TMP="/tmp/ffcheck.$$"
trap 'PROOT_TMP_DIR="$WORK/proot-tmp" "$PROOT" -0 -r "$RFS" --link2symlink -b /proc -b /dev /bin/rm -rf "$GUEST_TMP" >/dev/null 2>&1 || true; rm -rf "$WORK"' EXIT
mkdir -p "$WORK/proot-tmp"

run_guest() {
  local fast="$1"; shift
  if [ "$fast" = 1 ]; then
    PROOT_FAST_FSTAT=1 PROOT_TMP_DIR="$WORK/proot-tmp" "$PROOT" -0 -r "$RFS" --link2symlink -b /proc -b /dev "$@"
  else
    env -u PROOT_FAST_FSTAT PROOT_TMP_DIR="$WORK/proot-tmp" "$PROOT" -0 -r "$RFS" --link2symlink -b /proc -b /dev "$@"
  fi
}

run_guest 0 /bin/sh -c 'mkdir -p "$1"; printf x >"$1/a"; ln "$1/a" "$1/b"' sh "$GUEST_TMP"
count_l2s() {
  run_guest "$1" /bin/sh -c 'ls -a "$1" | /usr/bin/python3 -c '\''import sys; print(sum(line.startswith(".l2s") for line in sys.stdin))'\''' sh "$GUEST_TMP"
}
OFF="$(count_l2s 0)"
ON="$(count_l2s 1)"
printf 'L2S_VISIBLE_OFF=%s\nL2S_VISIBLE_ON=%s\n' "$OFF" "$ON"
UID_ON="$(run_guest 1 /usr/bin/stat -c %u /etc/passwd)"
printf 'UID_ON=%s\n' "$UID_ON"

GTK_CODE='import gi; gi.require_version("Gtk","4.0"); from gi.repository import Gtk'
if run_guest 0 /usr/bin/python3 -c "$GTK_CODE" >/dev/null 2>&1; then
  IMPORT_KIND=GTK4
  IMPORT_CODE="$GTK_CODE"
else
  IMPORT_KIND=json,ssl
  IMPORT_CODE='import json,ssl'
fi
printf 'IMPORT_KIND=%s\n' "$IMPORT_KIND"
median_ms() {
  local mode="$1"
  python3 - "$mode" "$RFS" "$PROOT" "$WORK/proot-tmp" "$IMPORT_CODE" <<'PY'
import os, statistics, subprocess, sys, time
mode, rootfs, proot, tmpdir, code = sys.argv[1:]
samples = []
for _ in range(5):
    env = os.environ.copy()
    env["PROOT_TMP_DIR"] = tmpdir
    env.pop("PROOT_FAST_FSTAT", None)
    if mode == "1":
        env["PROOT_FAST_FSTAT"] = "1"
    cmd = [proot, "-0", "-r", rootfs, "--link2symlink", "-b", "/proc", "-b", "/dev",
           "/usr/bin/python3", "-c", code]
    start = time.perf_counter_ns()
    subprocess.run(cmd, env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=True)
    samples.append((time.perf_counter_ns() - start) / 1_000_000)
print(round(statistics.median(samples)))
PY
}
GTK_OFF="$(median_ms 0)"
GTK_ON="$(median_ms 1)"
printf 'GTK_IMPORT_MS_OFF=%s\nGTK_IMPORT_MS_ON=%s\n' "$GTK_OFF" "$GTK_ON"
if [ "$ON" = "$OFF" ]; then
  echo 'VERDICT: SAFE_FOR_SESSION'
else
  echo 'VERDICT: UNSAFE_GETDENTS'
fi
