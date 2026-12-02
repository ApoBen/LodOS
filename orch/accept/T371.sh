#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
P=docs/screens/T371-mangohud.png
[ -s $P ] || { echo "no screenshot"; exit 1; }
[ $(stat -c %s $P) -gt 50000 ] || { echo "screenshot too small (black?)"; exit 1; }
grep -rqE 'MANGOHUD_FIELDS_OK=.*fps' orch/tasks/T371.md docs/research/*.md || { echo "no fields line"; exit 1; }
grep -rqiE 'RENDERER=.*(mali|panvk)' orch/tasks/T371.md docs/research/*.md || { echo "not on Mali/PanVK"; exit 1; }
echo PASS
