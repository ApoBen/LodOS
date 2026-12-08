#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
O=$(timeout 20m bash scripts/phone-learn-test.sh 2>&1) || { tail -20 <<<"$O"; exit 1; }
n=$(grep -oP "^LEARN_CARDS=\K[0-9]+" <<<"$O"); [ "${n:-0}" -ge 6 ]
[ -s docs/screens/T479-learn.png ]
echo PASS
