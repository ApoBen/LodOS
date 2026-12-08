#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
O=$(timeout 30m bash scripts/phone-openwith-test.sh 2>&1) || { tail -30 <<<"$O"; exit 1; }
grep -q "^OPENED_IN_LINUX=1$" <<<"$O"
echo PASS
