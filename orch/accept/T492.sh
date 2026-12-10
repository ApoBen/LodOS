#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
git diff --quiet HEAD -- CHANGELOG.md && { echo "CHANGELOG unchanged"; exit 1; } || true
grep -qi steam CHANGELOG.md
python3 -I tools/check-doc-links.py | tail -1
echo PASS
