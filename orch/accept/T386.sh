#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
S=scripts/phone-gpu-client.sh
bash -n "$S"
grep -q 'wchan' "$S" && grep -q 'stall_' "$S" || { echo "no stall capture in $S"; exit 1; }
grep -q 'STALL_CAPTURED=' "$S" || { echo "no STALL_CAPTURED output"; exit 1; }
for m in T316_CLIENT_DONE T316_DMABUFREQ_ T316_GLMARK_ 'CRASH='; do grep -q "$m" "$S" || { echo "marker $m lost"; exit 1; }; done
[ -f scripts/test-stall-capture.sh ] || { echo "no test"; exit 1; }
O=$(timeout 120 bash scripts/test-stall-capture.sh 2>&1) || { echo "$O"; echo "test failed"; exit 1; }
echo "$O" | tail -5
echo PASS
