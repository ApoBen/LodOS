#!/bin/bash
# fails until clean-profile dependency install + KiCad screenshot exist
cd "$(dirname "$0")/../.." || exit 1
grep -qE '^RESULT: CLEAN_DEPS_INSTALL=1 KICAD_WINDOW=1 SMALL_APP_INSTALL=1 KICAD_SHOT=1' orch/tasks/T632.md || { echo "no RESULT"; exit 1; }
[ -s docs/screens/T632-kicad.png ] || { echo "no kicad shot"; exit 1; }
bash scripts/phone-flatpak-test.sh 2>&1 | tail -20 | tee /dev/stderr | grep -q 'KICAD_WINDOW=1' || exit 1
echo PASS
