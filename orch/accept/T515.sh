#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
python3 -I tools/check-doc-links.py . > "${TMPDIR:-/tmp}/T515.dl" 2>&1 || { tail -5 "${TMPDIR:-/tmp}/T515.dl"; exit 1; }
grep -q "broken=0" "${TMPDIR:-/tmp}/T515.dl"
echo PASS
