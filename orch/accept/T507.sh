#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
O=$(timeout 20m bash scripts/phone-notify-test.sh 2>&1) || { tail -30 <<<"$O"; exit 1; }
grep -q "^ANDROID_NOTIFICATION=1$" <<<"$O"
echo PASS
