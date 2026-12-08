#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
python3 -I scripts/check-strings.py
grep -q check-strings scripts/selftest.sh
echo PASS
