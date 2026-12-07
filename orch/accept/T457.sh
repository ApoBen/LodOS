#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
python3 -m pytest -q tests/lodos-settings >/dev/null || { echo "unit tests fail"; exit 1; }
O=$(timeout 30m bash scripts/phone-lodos-settings-test.sh 2>&1) || { tail -30 <<<"$O"; echo "phone test failed"; exit 1; }
grep -E '^APPLIED_' <<<"$O"
for k in desktop_driver apps_gpu theme; do grep -q "^APPLIED_$k=" <<<"$O" || { echo "$k not applied"; exit 1; }; done
grep -q '^DESKTOP_UP=1' <<<"$O" || { echo "desktop not up after restart"; exit 1; }
[ -s docs/screens/T457-settings.png ] || { echo "no screenshot"; exit 1; }
echo PASS
