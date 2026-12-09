#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
python3 -I scripts/test_make_driver_index.py >/dev/null 2>&1 || { echo "unittest fail"; exit 1; }
[ "$(grep -c 'def test_' scripts/test_make_driver_index.py)" -ge 3 ] || { echo "<3 tests"; exit 1; }
echo PASS
