#!/bin/bash
set -e; cd "$(git rev-parse --show-toplevel)"
grep -q "^ROOT_CAUSE:" orch/tasks/T628.md || { echo "no ROOT_CAUSE"; exit 1; }
grep -rn "sudo-shim-tests" .github/workflows scripts tools 2>/dev/null | head -3
c=$(grep -rhoE "python3 [^ ]*sudo[^ ]*test[^ ]*\.py|python3 -m unittest [^\"']*sudo[^\"']*" .github/workflows scripts tools 2>/dev/null | head -1)
[ -n "$c" ] || { echo "cannot find CI sudo test command"; exit 1; }
env -i PATH=/usr/bin:/bin HOME=/tmp bash -c "$c" >/dev/null 2>&1 || { echo "sudo tests fail in clean env: $c"; exit 1; }
echo PASS
