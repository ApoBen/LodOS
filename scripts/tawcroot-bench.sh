#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Benchmark tawcroot vs proot on PC guest rootfs
# Usage: ./tawcroot-bench.sh (compares exec performance via compat() and time_case() checks)
# Needs: PC, proot and tawcroot binaries in build/, PC rootfs in build/pc-rootfs/
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Benchmark tawcroot vs proot on PC guest rootfs
# Usage: ./tawcroot-bench.sh (compares exec performance via compat() and time_case() checks)
# Needs: PC, proot and tawcroot binaries in build/, PC rootfs in build/pc-rootfs/

for f in "$PROOT" "$TAWC" "$SOURCE/bin/sh"; do
  [ -e "$f" ] || { echo "missing required input: $f" >&2; exit 1; }
done
# This task-specific path is disposable; discard a leftover from an interrupted run.
rm -rf -- "$RFS"
cleanup() { rm -rf -- "$RFS"; }
trap cleanup EXIT INT TERM
if ! cp -a "$SOURCE" "$RFS"; then
  # The prepared PC rootfs contains a mode-000 scratch directory. It is unrelated
  # to these CLI probes and cannot be copied by the unprivileged benchmark user.
  [ -x "$RFS/bin/sh" ] || { echo "rootfs copy failed" >&2; exit 1; }
  echo "NOTE rootfs copy skipped unreadable mode-000 scratch entry" >&2
fi

run_guest() {
  local backend=$1; shift
  case "$backend" in
    proot) "$PROOT" -0 -r "$RFS" -b /dev -b /proc "$@" ;;
    tawc) "$TAWC" -r "$RFS" -- "$@" ;;
  esac
}

compat() {
  local label=$1; shift
  local p=FAIL t=FAIL
  run_guest proot "$@" >/dev/null 2>&1 && p=PASS
  run_guest tawc "$@" >/dev/null 2>&1 && t=PASS
  if [ "$label" = id-uid ]; then
    [ "$(run_guest proot "$@" 2>/dev/null)" = 0 ] || p=FAIL
  fi
  echo "COMPAT $label proot=$p tawc=$t"
}

compat true /bin/true
compat pwd /bin/sh -c pwd
compat busy-loop /bin/bash -c 'for i in $(seq 2000); do :; done'
compat ls-share /bin/sh -c 'ls -R /usr/share >/dev/null'
compat dpkg-count /bin/sh -c 'dpkg -l | wc -l >/dev/null'
compat apt-sim /bin/sh -c 'apt-get -s install hello >/dev/null'
compat python-uid /usr/bin/python3 -c 'import os;print(os.getuid())'
compat font-count /bin/sh -c 'fc-list | wc -l >/dev/null'
compat links /bin/sh -c 'set -e; cd /tmp; rm -f t332-link t332-hard t332-target; : > t332-target; ln -s t332-target t332-link; ln t332-target t332-hard; test -L t332-link; test -f t332-hard; rm t332-link t332-hard t332-target'
compat id-uid /usr/bin/id -u

elapsed_ms() {
  local backend=$1; shift
  local start end
  start=$(date +%s%N)
  run_guest "$backend" "$@" >/dev/null 2>&1
  local rc=$?
  end=$(date +%s%N)
  [ "$rc" -eq 0 ] || return "$rc"
  echo $(( (end - start) / 1000000 ))
}
median5() {
  printf '%s\n' "$@" | sort -n | sed -n '3p'
}
time_case() {
  local label=$1; shift
  local -a p=() t=()
  local n v
  for n in 1 2 3 4 5; do
    v=$(elapsed_ms proot "$@") || { echo "timing failed: $label proot" >&2; return 1; }; p+=("$v")
    v=$(elapsed_ms tawc "$@") || { echo "timing failed: $label tawc" >&2; return 1; }; t+=("$v")
  done
  local pm tm
  pm=$(median5 "${p[@]}"); tm=$(median5 "${t[@]}")
  echo "TIME $label proot_ms=$pm tawc_ms=$tm"
}

time_case dpkg-list /usr/bin/dpkg -l
time_case ls-share /bin/sh -c 'ls -R /usr/share'
time_case python-pass /usr/bin/python3 -c pass
time_case find-so /bin/sh -c "find /usr/lib -name '*.so*' | wc -l"
