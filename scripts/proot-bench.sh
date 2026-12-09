#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Microbenchmark: native vs bwrap vs ld-direct vs tawcroot vs proot (GuestLaunch flags, minimal, no-seccomp).
# Prints one machine-parseable line per runner:
#   RUNNER=<name> FORK_EXEC_US=<n> STAT_US=<n> OPEN_US=<n> PY_START_MS=<n> FSTAT_US=<n> MMAP_US=<n> GETDENTS_US=<n> APP_START_MS=<n|na>
# Runs inside a temporary directory; never mutates build/pc-rootfs or the host session.
# Usage: scripts/proot-bench.sh (env: PROOT_BENCH_ROOTFS, PROOT_BENCH_PROOT, PROOT_BENCH_TAWCROOT, CC, FORK_N, STAT_N, FSTAT_N, OPEN_N, MMAP_N, GETDENTS_N, APP_RUNS)
# Needs: pc (built proot/tawcroot + build/pc-rootfs)
set -euo pipefail
export LC_ALL=C

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

RFS="${PROOT_BENCH_ROOTFS:-$ROOT/build/pc-rootfs}"
PROOT="${PROOT_BENCH_PROOT:-$ROOT/build/proot/x86_64/proot}"
TAWCROOT="${PROOT_BENCH_TAWCROOT:-$ROOT/third_party/src/tawc/build/tawcroot-host/tawcroot}"
CC="${CC:-cc}"

FORK_N="${FORK_N:-150}"
STAT_N="${STAT_N:-10000}"
FSTAT_N="${FSTAT_N:-10000}"
OPEN_N="${OPEN_N:-10000}"
MMAP_N="${MMAP_N:-10000}"
GETDENTS_N="${GETDENTS_N:-500}"
APP_RUNS="${APP_RUNS:-5}"

if [ ! -x "$PROOT" ]; then
  if command -v proot >/dev/null 2>&1; then
    PROOT="$(command -v proot)"
  else
    echo "[proot-bench] building x86_64 proot via scripts/build-proot-pc.sh" >&2
    bash "$ROOT/scripts/build-proot-pc.sh" >&2
  fi
fi

[ -x "$PROOT" ] || { echo "[proot-bench] missing proot binary: $PROOT" >&2; exit 1; }
[ -x "$RFS/bin/true" ] || { echo "[proot-bench] missing rootfs: $RFS (run scripts/pc-guest.sh setup)" >&2; exit 1; }

WORK="$(mktemp -d "${TMPDIR:-/tmp}/lodos-proot-bench.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/proot-tmp" "$WORK/bench-tmp"

BENCH_BIN="$WORK/bench-tmp/bench"
if ! "$CC" -O2 -Wall -Wextra -static "$ROOT/tools/proot-bench/bench.c" -o "$BENCH_BIN" 2>/dev/null; then
  "$CC" -O2 -Wall -Wextra "$ROOT/tools/proot-bench/bench.c" -o "$BENCH_BIN"
fi
chmod 755 "$BENCH_BIN"

BENCH_ARGS=(
  --fork-n "$FORK_N"
  --stat-n "$STAT_N"
  --fstat-n "$FSTAT_N"
  --open-n "$OPEN_N"
  --mmap-n "$MMAP_N"
  --getdents-n "$GETDENTS_N"
  --app-runs "$APP_RUNS"
)

GUEST_ENV=(
  HOME=/root
  PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
  TERM=xterm
  LANG=C.UTF-8
)

# 1. native (host kernel, no chroot/ptrace; filesystem micro-ops target $RFS paths directly)
HOST_PY="$(type -P python3)"
HOST_TRUE="$(type -P true || echo /bin/true)"
HOST_APP="none"
HOST_APP_ARG="--version"
if type -P gnome-text-editor >/dev/null 2>&1; then
  HOST_APP="$(type -P gnome-text-editor)"
elif type -P gtk4-demo >/dev/null 2>&1; then
  HOST_APP="$(type -P gtk4-demo)"
  HOST_APP_ARG="--help"
fi
"$BENCH_BIN" --runner native --prefix "$RFS" \
  --true-bin "$HOST_TRUE" --python "$HOST_PY" \
  --app "$HOST_APP" --app-arg "$HOST_APP_ARG" \
  "${BENCH_ARGS[@]}"

# 2. bwrap (kernel userns + mount ns on the exact guest rootfs: zero-ptrace reference)
if command -v bwrap >/dev/null 2>&1; then
  if bwrap --unshare-user --uid 0 --gid 0 --ro-bind "$RFS" / \
      --dev-bind /dev /dev --proc /proc --ro-bind /sys /sys \
      --bind "$WORK/bench-tmp" /tmp --chdir /root \
      /usr/bin/env -i "${GUEST_ENV[@]}" /bin/true >/dev/null 2>&1; then
    bwrap --unshare-user --uid 0 --gid 0 --ro-bind "$RFS" / \
      --dev-bind /dev /dev --proc /proc --ro-bind /sys /sys \
      --bind "$WORK/bench-tmp" /tmp --chdir /root \
      /usr/bin/env -i "${GUEST_ENV[@]}" /tmp/bench --runner bwrap "${BENCH_ARGS[@]}"
  fi
fi

# 3. ld-direct (ptrace-free direct guest ld.so invocation, Winlator/DroidDeck/grun style)
GUEST_LD="$RFS/lib64/ld-linux-x86-64.so.2"
GUEST_LP="$RFS/lib/x86_64-linux-gnu:$RFS/usr/lib/x86_64-linux-gnu:$RFS/usr/lib"
GUEST_PY="$(readlink -f "$RFS/usr/bin/python3" 2>/dev/null || echo "$RFS/usr/bin/python3")"
if [ -x "$GUEST_LD" ] && [ -x "$GUEST_PY" ]; then
  GUEST_APP="$RFS/usr/bin/gnome-text-editor"
  [ -x "$GUEST_APP" ] || GUEST_APP="none"
  "$BENCH_BIN" --runner ld-direct --prefix "$RFS" \
    --ld "$GUEST_LD" --lib-path "$GUEST_LP" \
    --true-bin "$RFS/bin/true" --python "$GUEST_PY" --app "$GUEST_APP" \
    "${BENCH_ARGS[@]}"
fi

# 4. tawcroot (seccomp RET_TRAP + in-process SIGSYS + userland ELF loader, no ptrace)
if [ -x "$TAWCROOT" ]; then
  (cd / && exec "$TAWCROOT" -r "$RFS" \
    -b /dev:/dev -b /proc:/proc -b /sys:/sys -b "$WORK/bench-tmp:/tmp" -- \
    /usr/bin/env -i "${GUEST_ENV[@]}" /tmp/bench --runner tawcroot "${BENCH_ARGS[@]}")
fi

# 5. proot (exact GuestLaunch.kt flags: -0 --link2symlink --sysvipc --kill-on-exit, seccomp ON)
(cd / && PROOT_TMP_DIR="$WORK/proot-tmp" exec "$PROOT" -0 -r "$RFS" \
  --link2symlink --sysvipc --kill-on-exit \
  -b /dev -b /proc -b /sys -b "$WORK/bench-tmp:/tmp" -w /root \
  /usr/bin/env -i "${GUEST_ENV[@]}" /tmp/bench --runner proot "${BENCH_ARGS[@]}")

# 6. proot-min (seccomp ON, without -0 / --link2symlink / --sysvipc: isolates extension SYSEXIT cost)
(cd / && PROOT_TMP_DIR="$WORK/proot-tmp" exec "$PROOT" -r "$RFS" \
  --kill-on-exit \
  -b /dev -b /proc -b /sys -b "$WORK/bench-tmp:/tmp" -w /root \
  /usr/bin/env -i "${GUEST_ENV[@]}" /tmp/bench --runner proot-min "${BENCH_ARGS[@]}")

# 7. proot-noseccomp (exact GuestLaunch.kt flags with PROOT_NO_SECCOMP=1: isolates seccomp mode 2 gain)
(cd / && PROOT_NO_SECCOMP=1 PROOT_TMP_DIR="$WORK/proot-tmp" exec "$PROOT" -0 -r "$RFS" \
  --link2symlink --sysvipc --kill-on-exit \
  -b /dev -b /proc -b /sys -b "$WORK/bench-tmp:/tmp" -w /root \
  /usr/bin/env -i "${GUEST_ENV[@]}" /tmp/bench --runner proot-noseccomp "${BENCH_ARGS[@]}")
