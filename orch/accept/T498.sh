#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
[ -s docs/GETTING_STARTED.md ] && [ -s docs/GETTING_STARTED.tr.md ]
grep -q GETTING_STARTED README.md && grep -q GETTING_STARTED README.tr.md
python3 -I tools/check-doc-links.py | tail -1
echo PASS
