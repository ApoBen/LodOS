#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
O=$(timeout 40m bash scripts/phone-power-test.sh 2>&1) || { tail -30 <<<"$O"; exit 1; }
grep -E "^IDLE_CPU_PCT=" <<<"$O"; grep -q "^THERMAL_CAP_OK=1$" <<<"$O"
echo PASS
