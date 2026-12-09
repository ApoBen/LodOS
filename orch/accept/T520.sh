#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
python3 -I tools/test_steam_closure.py >/dev/null 2>&1 || { echo "unittest fail"; exit 1; }
[ "$(grep -c "def test_" tools/test_steam_closure.py)" -ge 3 ]
echo PASS
