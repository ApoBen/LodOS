#!/bin/bash
cd "$(git rev-parse --show-toplevel)" || exit 1
grep -q '^RESULT: PHOTOCRAFT=OK FILMCRAFT=OK FASTFETCH=1' orch/tasks/T668.md || { echo "no RESULT"; exit 1; }
for s in photocraft filmcraft fastfetch; do [ -s docs/screens/T668-$s.png ] || { echo "no $s shot"; exit 1; }; done
grep -q fastfetch android/app/src/main/java/org/lodos/app/DesktopPackages.kt || { echo "fastfetch not in default packages"; exit 1; }
echo PASS
