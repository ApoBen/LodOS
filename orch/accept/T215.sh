#!/bin/bash
set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
O=$(timeout 1200 bash scripts/ci-native.sh 2>&1); rc=$?; echo "$O" | tail -4
[ $rc = 0 ] && ! grep -q 'CI-NATIVE FAIL' <<<"$O" && grep -q 'desc-template\|desc_template' <<<"$O$(cat scripts/ci-native.sh)" && echo PASS || exit 1
