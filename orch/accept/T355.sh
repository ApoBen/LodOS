#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
P=patches/proot/0002-opt-in-fast-fstat.patch
grep -E '^\+.*PR_getdents64' $P && { echo "patch still skips getdents64"; exit 1; }
grep -qE '^\+.*PR_fstat' $P || { echo "fstat skip gone"; exit 1; }
O=$(timeout 30m bash scripts/proot-fastfstat-check.sh 2>&1) || { tail -20 <<<"$O"; echo "check rc!=0"; exit 1; }
grep -P '^(L2S|UID|GTK|VERDICT)' <<<"$O"
grep -qx 'L2S_VISIBLE_ON=0' <<<"$O" || { echo "l2s still visible"; exit 1; }
grep -qx 'VERDICT: SAFE_FOR_SESSION' <<<"$O" || { echo "verdict not safe"; exit 1; }
grep -q 'Session check (T355)' patches/proot/README.md || { echo "README lacks T355"; exit 1; }
echo PASS
