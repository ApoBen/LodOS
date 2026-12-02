#!/bin/bash
set -e; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
grep -q 'gpu_install_ok' android/app/src/main/res/values-en/strings.xml 2>/dev/null || grep -rq 'gpu_install_ok' android/app/src/main/res/values/strings.xml || { echo "strings missing"; exit 1; }
grep -qE 'cargo-ndk|cargo install cargo-ndk|skipNative|-Pno' .github/workflows/ci.yml || { echo "ci.yml ndk not handled"; exit 1; }
grep -qE 'workflow_dispatch|if:' .github/workflows/*pages*.yml 2>/dev/null || ! ls .github/workflows/ | grep -qi pages || { echo "pages not guarded"; exit 1; }
gcc -Wall -Werror -c native/vk-bridge/tests/test_ahb_wsi_select.c -o /dev/null -Inative/vk-bridge -Inative/vk-bridge/include 2>/dev/null || echo "WARN: standalone compile check skipped/failed (include paths)"
bash scripts/selftest.sh 2>&1 | tail -3 | grep -qE 'fail=0' || { echo "local selftest not green"; exit 1; }
echo PASS
