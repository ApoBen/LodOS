#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# R78: run a guest command in a throwaway rootfs under bwrap with private
# pid+mount+ipc+uts namespaces, so guest systemd/proot spikes cannot signal or
# see host processes. usage:
#   scripts/spike-sandbox.sh --make <name>      copy build/pc-rootfs -> build/spike-rootfs-<name>, print path
#   scripts/spike-sandbox.sh <rootfs-dir> <cmd...>
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BASE=$ROOT/build/pc-rootfs

if [ "${1:-}" = --make ]; then
  [ $# -eq 2 ] || { echo "usage: $0 --make <name>" >&2; exit 2; }
  [ -d "$BASE" ] || { echo "missing $BASE" >&2; exit 1; }
  DST=$ROOT/build/spike-rootfs-$2
  if [ ! -e "$DST" ]; then
    # unreadable guest dirs (e.g. tmp/lodos-gpu mode 000) are copied empty
    rm -rf "$DST.part"; mkdir -p "$DST.part"
    cp -a --reflink=auto "$BASE/." "$DST.part/" 2>/dev/null || true
    [ -x "$DST.part/bin/sh" ] || { rm -rf "$DST.part"; echo "copy of $BASE failed" >&2; exit 1; }
    mv "$DST.part" "$DST"
  fi
  echo "$DST"
  exit 0
fi

[ $# -ge 2 ] || { sed -n '5,9p' "$0" >&2; exit 2; }
RFS=$1; shift
[ -d "$RFS" ] || { echo "no such rootfs: $RFS" >&2; exit 1; }
RFS=$(cd "$RFS" && pwd -P)
if [ "$RFS" = "$(cd "$BASE" 2>/dev/null && pwd -P)" ]; then
  echo "refusing to run guest code from $BASE; use '$0 --make <name>'" >&2
  exit 1
fi

exec bwrap --bind "$RFS" / \
  --proc /proc --dev /dev --tmpfs /run --tmpfs /tmp \
  --unshare-user --unshare-pid --unshare-ipc --unshare-uts --unshare-cgroup-try \
  --die-with-parent --hostname lodos-spike --clearenv \
  --setenv HOME /root \
  --setenv PATH /usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
  --setenv TERM "${TERM:-xterm}" --setenv LANG C.UTF-8 \
  --chdir /root -- "$@"
