#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
python3 -I native/lodos-fg/tools/test_embed_spv.py >/dev/null 2>&1 || { echo "unittest fail"; exit 1; }
[ "$(grep -c 'def test_' native/lodos-fg/tools/test_embed_spv.py)" -ge 3 ] || { echo "<3 tests"; exit 1; }
echo PASS
