#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
python3 -I -m unittest discover -s guest/gamecenter -p "test_*.py" 2>&1 | tail -3
grep -q gamecenter scripts/selftest.sh
echo PASS
