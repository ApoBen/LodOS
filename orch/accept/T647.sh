#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
grep -q '^RESULT: COLORTEST=ok VIDEO=ok DESKTOP=ok' orch/tasks/T647.md || { echo "RESULT not all ok"; exit 1; }
for f in docs/screens/T647-alien-intro.png docs/screens/T647-desktop.png; do [ -s $f ] || { echo "missing $f"; exit 1; }; done
scripts/phone-colortest.sh 2>&1 | tail -3 | grep -q '255,0,0' || { echo "colortest fail"; exit 1; }
echo PASS
