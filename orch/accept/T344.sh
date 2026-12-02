#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
grep -q 'APP_UID' scripts/pc-app-matrix.sh || { echo "no APP_UID option"; exit 1; }
O=$(APP_UID=1000 timeout 30m bash scripts/pc-app-matrix.sh 2>&1) || { tail -40 <<<"$O"; echo "matrix rc!=0"; exit 1; }
grep -E '^APP=' <<<"$O"
n=$(grep -oP '^APP=nautilus STATUS=OK COLD_MS=\K[0-9]+' <<<"$O") || { echo "nautilus not OK"; exit 1; }
[ "$n" -lt 1500 ] || { echo "nautilus cold $n >= 1500"; exit 1; }
ok=$(grep -cE '^APP=\S+ STATUS=OK' <<<"$O" || true); [ "$ok" -ge 5 ] || { echo "only $ok apps OK"; exit 1; }
D=docs/research/app-startup-pc.md
grep -q '^## Non-root app identity' $D || { echo "doc section missing"; exit 1; }
grep -qE '^NONROOT: APP=nautilus STATUS=OK COLD_MS=[0-9]+' $D || { echo "no NONROOT nautilus line"; exit 1; }
grep -qE '^VERDICT_UID: (adopt|reject) \S' $D || { echo "no VERDICT_UID"; exit 1; }
echo PASS
