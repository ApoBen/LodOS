#!/bin/bash
cd "$(git rev-parse --show-toplevel)"
grep -q "^FINDING:" orch/tasks/T611.md && grep -q "^NEXT:" orch/tasks/T611.md || { echo "need FINDING/NEXT"; exit 1; }
echo PASS
