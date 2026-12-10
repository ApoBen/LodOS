#!/bin/bash
set -e; cd "$(git rev-parse --show-toplevel)"
n=$(grep -oP '^RESULT: SHOTS=\K[0-9]+' orch/tasks/T627.md) || { echo "no RESULT"; exit 1; }
[ "$n" -ge 3 ] || { echo "need >=3 shots"; exit 1; }
for f in game hades steam; do [ docs/site/img/$f.webp -nt orch/tasks/T618.md ] || { echo "$f.webp not refreshed"; exit 1; }; done
echo PASS
