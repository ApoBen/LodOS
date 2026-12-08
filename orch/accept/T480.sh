#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
O=$(timeout 40m bash scripts/phone-game-perf-test.sh 2>&1) || { tail -20 <<<"$O"; exit 1; }
grep -E "^(PERF_)" <<<"$O"
python3 - "$O" <<PY
import re,sys
t=sys.argv[1]; a=float(re.search(r"^PERF_AVG=([0-9.]+)",t,re.M).group(1)); l=float(re.search(r"^PERF_LOW1=([0-9.]+)",t,re.M).group(1))
print("avg",a,"low1",l); sys.exit(0 if a>=55 and l>=0.6*a else 1)
PY
echo PASS
