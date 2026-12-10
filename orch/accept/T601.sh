#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
python3 -I guest/sudo/test_sudo.py >/dev/null 2>&1 || { echo "unittest fail"; exit 1; }
[ "$(grep -c 'def test_' guest/sudo/test_sudo.py)" -ge 3 ]
echo PASS
