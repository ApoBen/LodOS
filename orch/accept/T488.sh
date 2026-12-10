#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
! grep -rn "targetSdk = 35" docs/*.md
python3 -I tools/check-doc-links.py | tail -1
echo PASS
