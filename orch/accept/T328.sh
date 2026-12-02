#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
source orch/env.sh >/dev/null 2>&1 || true
for a in aarch64 x86_64; do
  O=$(ARCH=$a timeout 20m bash scripts/build-tawcroot.sh 2>&1) || { tail -30 <<<"$O"; echo "$a build fail"; exit 1; }
  grep -q "^TAWCROOT_BUILT arch=$a" <<<"$O" || { echo "no built line $a"; exit 1; }
done
f=build/tawcroot/aarch64/tawcroot; file "$f" | grep -q 'aarch64' || { echo "not aarch64"; exit 1; }
file "$f" | grep -q 'statically linked' || { echo "not static"; exit 1; }
x=$PWD/build/tawcroot/x86_64/tawcroot; R=$(ls -d "$PWD"/build/pc-rootfs* 2>/dev/null | head -1)
if [ -n "$R" ]; then (cd / && "$x" -r "$R" -- /bin/true) 2>&1 || { echo "x86_64 smoke fail"; exit 1; }; fi
echo PASS
