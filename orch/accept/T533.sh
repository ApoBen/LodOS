#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
python3 -I native/flatpak-bwrap/test_lodos_bwrap_spawner.py >/dev/null 2>&1 || { echo "unittest fail"; exit 1; }
[ "$(grep -c 'def test_' native/flatpak-bwrap/test_lodos_bwrap_spawner.py)" -ge 3 ] || { echo "<3 tests"; exit 1; }
echo PASS
