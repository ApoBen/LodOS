#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
P=docs/screens/T371-mangohud.png
[ -s $P ] || { echo "no screenshot"; exit 1; }
[ $(stat -c %s $P) -gt 50000 ] || { echo "screenshot too small (black?)"; exit 1; }
grep -rqE 'MANGOHUD_FIELDS_OK=.*fps' orch/tasks/T371.md docs/research/*.md || { echo "no fields line"; exit 1; }
grep -rqiE 'RENDERER=.*(mali|panvk)' orch/tasks/T371.md docs/research/*.md || { echo "not on Mali/PanVK"; exit 1; }
[ "$(sha256sum $P | cut -c1-64)" != "a3697c7c43ceea7f953b0ac9905ca4b7ecb132fa71f36c5bc191b960c995772e" ] || { echo "same wallpaper PNG as a3"; exit 1; }
OK=$(grep -hoE 'MANGOHUD_FIELDS_OK=[^ ]*' orch/tasks/T371.md docs/research/*.md | tail -1)
for f in fps gpu_name cpu_stats ram; do grep -q "$f" <<<"$OK" || { echo "field $f missing in OK"; exit 1; }; done
echo PASS
