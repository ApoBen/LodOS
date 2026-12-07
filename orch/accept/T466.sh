#!/bin/bash
set -e; cd "$(git rev-parse --show-toplevel)"
left=$(grep -rlE 'screencap' scripts orch/accept | grep -vE 'scripts/lodos-screencap.sh|orch/accept/T466.sh' | xargs -r grep -lE '(shell|exec-out)[^|]*screencap' || true)
[ -z "$left" ] || { echo "direct screencap still in: $left"; exit 1; }
for f in $(git diff --name-only HEAD~1 -- scripts orch/accept | grep '\.sh$'); do bash -n "$f"; done
echo PASS
