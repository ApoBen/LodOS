#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
S=$(sed -n '/^## PC tawcroot session T360/,$p' docs/research/proot-overhead.md)
[ -n "$S" ] || { echo "no section"; exit 1; }
grep -qE 'ROOT_CAUSE: .{10,}' <<<"$S" || { echo "no root cause"; exit 1; }
[ $(grep -cE 'APP=\S+ RUNNER=tawcroot COLD_MS=[0-9]+ WARM_MS=[0-9]+' <<<"$S") -ge 4 ] || { echo "need >=4 tawcroot rows"; exit 1; }
[ $(grep -cE 'APP=\S+ RUNNER=proot COLD_MS=[0-9]+ WARM_MS=[0-9]+' <<<"$S") -ge 4 ] || { echo "need >=4 proot rows"; exit 1; }
ARCH=x86_64 bash scripts/build-tawcroot.sh >/dev/null 2>&1 || { echo "tawcroot build fails"; exit 1; }
echo PASS
