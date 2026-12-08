#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
grep -q 'heads' scripts/lodos-screencap.sh
O=$(bash scripts/phone-screencap-guard-test.sh 2>&1) || { tail -20 <<<"$O"; echo "guard test failed"; exit 1; }
grep -q '^HEADSUP_REFUSED=1$' <<<"$O" && grep -q '^CLEAN_CAPTURED=1$' <<<"$O" || { echo "$O" | tail -5; exit 1; }
echo PASS
