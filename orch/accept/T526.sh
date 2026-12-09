#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
python3 -I tools/test_check_arch_paths.py >/dev/null 2>&1 || { echo "unittest fail"; exit 1; }
[ "$(grep -c "def test_" tools/test_check_arch_paths.py)" -ge 3 ]
python3 -I tools/check-arch-paths.py >/dev/null 2>&1 || { echo "doc paths still missing"; python3 -I tools/check-arch-paths.py | head -5; exit 1; }
echo PASS
