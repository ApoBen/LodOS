#!/bin/bash
set -e; cd "$(git rev-parse --show-toplevel)"
grep -q "^RESULT: BAZAAR_LISTED=1 KICAD_WINDOW=1 FLATHUB_DEFAULT=1 APP_IN_GRID=1" orch/tasks/T630.md || { echo "no RESULT"; exit 1; }
[ -s docs/screens/T630-bazaar.png ] || { echo "no screenshot"; exit 1; }
O=$(timeout 40m bash scripts/phone-flatpak-test.sh 2>&1) || { tail -20 <<<"$O"; echo "flatpak test failed"; exit 1; }
grep -q "BAZAAR_RUN_OK=1" <<<"$O" || { echo "bazaar not running"; exit 1; }
echo PASS
