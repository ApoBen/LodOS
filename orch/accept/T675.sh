#!/bin/bash
cd "$(git rev-parse --show-toplevel)" || exit 1
grep -q '^RESULT: STEAM_PROOF=1' orch/tasks/T675.md || { echo "no RESULT"; exit 1; }
[ -s docs/screens/T675-steam.png ] || exit 1
echo PASS
