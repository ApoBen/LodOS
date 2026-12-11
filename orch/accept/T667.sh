#!/bin/bash
cd "$(git rev-parse --show-toplevel)" || exit 1
grep -qE '^RESULT: APP_OPEN=([0-9]+)/\1 BAZAAR_OK=1' orch/tasks/T667.md || { echo "no RESULT"; exit 1; }
[ -x scripts/phone-app-open-test.sh ] || exit 1
O=$(timeout 60m bash scripts/phone-app-open-test.sh 2>&1); tail -5 <<<"$O"
grep -qE 'APP_OPEN=([0-9]+)/\1$' <<<"$O" || exit 1
echo PASS
