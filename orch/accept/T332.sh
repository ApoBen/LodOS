#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
O=$(timeout 30m bash scripts/tawcroot-bench.sh 2>&1) || { tail -30 <<<"$O"; echo "bench rc!=0"; exit 1; }
[ $(grep -cP '^COMPAT \S+ proot=(PASS|FAIL) tawc=(PASS|FAIL)' <<<"$O") -ge 8 ] || { echo "need >=8 COMPAT lines"; exit 1; }
[ $(grep -cP '^TIME \S+ proot_ms=[0-9]+ tawc_ms=[0-9]+' <<<"$O") -ge 4 ] || { echo "need >=4 TIME lines"; exit 1; }
grep -qP '^COMPAT \S+ proot=PASS tawc=PASS' <<<"$O" || { echo "tawc passes nothing"; exit 1; }
D=docs/research/tawcroot-pc.md
for s in '## Compat' '## Timing' '## VERDICT'; do grep -q "^$s" $D || { echo "missing $s"; exit 1; }; done
[ ! -e build/spike-rootfs-T332 ] || { echo "throwaway rootfs left"; exit 1; }
echo PASS
