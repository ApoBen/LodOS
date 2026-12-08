#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
bash scripts/ci-native.sh >/dev/null
! git ls-files | grep -q "^CMakeFiles/"
! grep -n "continue-on-error: true" .github/workflows/ci.yml
for f in orch/accept/*.sh; do head -1 "$f" | grep -q "^#!" || { echo "no shebang $f"; exit 1; }; done
echo PASS
