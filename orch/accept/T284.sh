#!/bin/bash
set -e; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
f=android/app/src/main/java/org/lodos/app/DesktopPackages.kt
n=$(grep -c 'librsvg2-common' $f)
[ "$n" -ge 2 ] || { echo "DesktopPackages: librsvg2-common count $n <2"; exit 1; }
grep -q 'hicolor-icon-theme' $f || { echo "no hicolor"; exit 1; }
grep -rlq 'librsvg2-common' scripts || { echo "no scripts updated"; exit 1; }
echo PASS
