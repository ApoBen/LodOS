#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
O=$(timeout 30m bash scripts/phone-controls-editor-test.sh 2>&1) || { tail -30 <<<"$O"; exit 1; }
grep -q "^PROFILE_SAVED=1$" <<<"$O" && grep -q "^PROFILE_APPLIED=1$" <<<"$O"
echo PASS
