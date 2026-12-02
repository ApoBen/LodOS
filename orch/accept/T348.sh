#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
D=docs/research/proot-overhead.md
grep -q '^## Phone results T348' $D || { echo "no section"; exit 1; }
S=$(sed -n '/^## Phone results T348/,$p' $D)
[ $(grep -cE 'APP=\S+ RUNNER=\S+ COLD_MS=[0-9]+ WARM_MS=[0-9]+' <<<"$S") -ge 6 ] || { echo "need >=6 app rows"; exit 1; }
grep -qE 'BENCH=tawcroot' <<<"$S" || { echo "no tawcroot bench"; exit 1; }
grep -qE 'COMPAT_phosh=' <<<"$S" || { echo "no compat"; exit 1; }
grep -qE 'VERDICT: (tawcroot-default|tawcroot-optin|proot-stays)' <<<"$S" || { echo "no verdict"; exit 1; }
echo PASS
