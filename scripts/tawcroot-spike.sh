#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# T176: tawcroot (wmww/tawc, rootless seccomp+SIGSYS chroot, no ptrace) vs proot (D4) on PC x86_64.
# Read-only use of build/pc-rootfs (never written to: no mkdir/bind targets created in it).
# Output lines (parsed by orch/accept/T176.sh):
#   TAWCROOT_OK <cmd> | TAWCROOT_FAIL <cmd> <err>
#   PROOT_OK <cmd>    | PROOT_FAIL <cmd> <err>
#   TIME tawcroot true200=<ms> | TIME proot true200=<ms>
# usage: scripts/tawcroot-spike.sh            (env: N=200 loop count)
#   TAWC_COMMIT=<sha>  test another tawc commit (default: the a49a407 pin)
#   TAWC_NO_PATCH=1    skip patches/tawc/*.patch (check whether upstream still has the bug)
set -euo pipefail
export LC_ALL=C   # tawc Makefile greps readelf output in English ("Type:")
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
TAWC_URL=https://github.com/wmww/tawc.git
TAWC_COMMIT=${TAWC_COMMIT:-a49a4075228f4801dadc1eee584aed33fe8ea4ce}   # same pin as docs/research/zero-copy-display.md
SRC=$ROOT/third_party/src/tawc
TAWCROOT=$SRC/build/tawcroot-host/tawcroot
RFS=$ROOT/build/pc-rootfs
PROOT=$ROOT/build/proot/x86_64/proot
STATE=$ROOT/build/pc-guest              # proot tmp dir (same as scripts/pc-guest.sh)
N=${N:-200}
log() { echo "[tawcroot-spike] $*" >&2; }

# 1. source at pinned commit (third_party/src is gitignored)
if [ ! -d "$SRC/.git" ]; then
  mkdir -p "$ROOT/third_party/src"
  git clone -q "$TAWC_URL" "$SRC"
fi
if [ "$(git -C "$SRC" rev-parse HEAD)" != "$TAWC_COMMIT" ]; then
  git -C "$SRC" fetch -q origin "$TAWC_COMMIT" 2>/dev/null || git -C "$SRC" fetch -q origin
  git -C "$SRC" -c advice.detachedHead=false checkout -q -f "$TAWC_COMMIT"
fi
# Clean tree at the pin: drop patches left by an earlier run (the clone is scratch, gitignored).
[ -n "${TAWC_NO_PATCH:-}" ] && git -C "$SRC" checkout -q -- .

# 1b. LodOS patches on top of the pin (patches/tawc/*.patch, T179). Idempotent: a patch whose
# reverse applies is already in the tree and is skipped.
PIN_OLD=a49a4075228f4801dadc1eee584aed33fe8ea4ce
for p in "$ROOT"/patches/tawc/*.patch; do
  [ -e "$p" ] || continue
  [ -n "${TAWC_NO_PATCH:-}" ] && continue
  # *-main.patch targets tawc main (not the old pin); other patches target the old pin.
  case "$p" in
    *-main.patch) [ "$TAWC_COMMIT" != "$PIN_OLD" ] || continue ;;
    *) [ "$TAWC_COMMIT" = "$PIN_OLD" ] || continue ;;
  esac
  if git -C "$SRC" apply --check --reverse "$p" 2>/dev/null; then continue; fi
  log "applying $(basename "$p")"
  git -C "$SRC" apply "$p" || { log "patch failed: $p"; exit 1; }
done

# 2. build tawcroot (host x86_64, static, freestanding). Build cmd: make -C tawcroot tawcroot (CC=cc)
# Always run make: it rebuilds only when sources changed (checkout/patch touch mtimes).
log "building tawcroot: make -C third_party/src/tawc/tawcroot tawcroot"
make -C "$SRC/tawcroot" -j"$(nproc)" tawcroot >&2
[ -x "$PROOT" ] || { log "missing $PROOT (run scripts/build-proot-pc.sh)"; exit 1; }
[ -x "$RFS/bin/sh" ] || { log "missing rootfs $RFS (run scripts/pc-guest.sh setup)"; exit 1; }
mkdir -p "$STATE/tmp"

# Guest commands. Label = first word(s) used in OK/FAIL lines.
CMDS=(
  "apt-get --version|/usr/bin/apt-get --version"
  "dpkg -l|/bin/sh -c 'dpkg -l | wc -l'"
  "python3 ssl|/usr/bin/python3 -c 'import ssl; print(ssl.OPENSSL_VERSION)'"
  "ls /proc/self/fd|/bin/bash -c 'ls /proc/self/fd'"
  "pwd|/bin/sh -c pwd"
  "fork-exec x200|/bin/bash -c 'for i in \$(seq 200); do /bin/true; done; echo done'"
)

# Backend runners. Both run from "/" so the host cwd is valid; guest cwd set inside.
run_tawcroot() { # $@ = guest argv
  (cd / && exec "$TAWCROOT" -r "$RFS" -b /dev:/dev -b /proc:/proc -b /sys:/sys -- \
     /usr/bin/env -i HOME=/root PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
     TERM=xterm LANG=C.UTF-8 "$@")
}
run_proot() { # $@ = guest argv; same flags as scripts/pc-guest.sh (minus shm/xdg binds: rootfs stays untouched)
  (cd / && PROOT_TMP_DIR=$STATE/tmp exec "$PROOT" -0 -r "$RFS" \
     --link2symlink --sysvipc --kill-on-exit \
     -b /dev -b /proc -b /sys -w /root \
     /usr/bin/env -i HOME=/root PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
     TERM=xterm LANG=C.UTF-8 "$@")
}

check() { # $1=tag $2=runner-fn $3=label $4=guest cmd string
  local tag=$1 fn=$2 label=$3 cmd=$4 out rc=0
  out=$($fn /bin/sh -c "$cmd" 2>&1) || rc=$?
  local summary; summary=$(tr '\n' ' ' <<<"$out" | tr -d '\r' | cut -c1-120)
  # shells print "getcwd() failed" on stderr but may still exit 0: that is the bug, not OK
  if [ $rc -eq 0 ] && ! grep -q 'getcwd' <<<"$out"; then
    echo "${tag}_OK $label => ${summary}"
  else
    echo "${tag}_FAIL $label $(tail -1 <<<"$out" | tr -d '\r' | cut -c1-160) (rc=$rc)"
  fi
}

bench() { # $1=tag $2=runner-fn ; prints TIME line
  local tag=$1 fn=$2 i t0 t1 rc=0
  t0=$(date +%s%N)
  for ((i = 0; i < N; i++)); do
    $fn /bin/true >/dev/null 2>&1 || { rc=$?; break; }
  done
  t1=$(date +%s%N)
  if [ $rc -ne 0 ]; then echo "TIME $tag true200=FAIL(rc=$rc)"; return; fi
  echo "TIME $tag true200=$(( (t1 - t0) / 1000000 ))"
}

# Guest-side commands run via /bin/sh -c. apt-get/python3 are direct execs; wrap them so
# the same string works through check(). Run each through the runner.
for spec in "${CMDS[@]}"; do
  label=${spec%%|*}; cmd=${spec#*|}
  check TAWCROOT run_tawcroot "$label" "$cmd"
  check PROOT    run_proot    "$label" "$cmd"
done

bench tawcroot run_tawcroot
bench proot    run_proot
