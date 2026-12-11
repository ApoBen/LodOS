#!/bin/bash
cd "$(git rev-parse --show-toplevel)" || exit 1
grep -q '^RESULT: CONSOLE_OK=5/5 NO_STALL=1' orch/tasks/T658.md || { echo "no RESULT"; exit 1; }
[ -x scripts/phone-console-open-test.sh ] || exit 1
O=$(timeout 20m bash scripts/phone-console-open-test.sh 2>&1); tail -5 <<<"$O"; grep -q 'CONSOLE_OK=5/5' <<<"$O" || exit 1
echo PASS
