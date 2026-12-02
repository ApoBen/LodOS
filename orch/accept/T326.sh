#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
P=$(ls patches/proot/0001-*.patch 2>/dev/null | head -1); [ -n "$P" ] || { echo "no patch"; exit 1; }
grep -q 'args\[1\]\|traced_ioctls' "$P" || { echo "patch lacks arg filter"; exit 1; }
for s in What Why Test Upstreamable; do grep -qi "$s" patches/proot/README.md || { echo "README missing $s"; exit 1; }; done
grep -q 'patches/proot' scripts/build-proot.sh || { echo "build script does not apply patches"; exit 1; }
grep -qi 'termux/proot' UPSTREAM.md || { echo "no UPSTREAM row"; exit 1; }
source orch/env.sh >/dev/null 2>&1 || true
O=$(timeout 30m bash scripts/build-proot.sh 2>&1) || { tail -30 <<<"$O"; echo "build fail"; exit 1; }
grep -q 'traced_ioctls\|add_trace_ioctl' third_party/src/proot/src/syscall/seccomp.c || { echo "patch not applied in tree"; exit 1; }
B=$(ls build/proot/arm64/*proot* 2>/dev/null | head -1); [ -n "$B" ] && [ "$B" -nt "$P" ] || { echo "no fresh arm64 binary"; exit 1; }
file "$B" | grep -q aarch64 || { echo "not aarch64"; exit 1; }
O2=$(bash scripts/build-proot.sh 2>&1) || { tail -20 <<<"$O2"; echo "rerun not idempotent"; exit 1; }
echo PASS
