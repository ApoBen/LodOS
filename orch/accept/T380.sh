#!/bin/bash
set -e; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
P=patches/panvk-kbase/0005-fd-props-no-import.patch
[ -s "$P" ] || { echo "no $P"; exit 1; }
grep -qi 'MemoryFdProperties' "$P" || { echo "patch does not touch GetMemoryFdPropertiesKHR"; exit 1; }
grep -q '0005-fd-props-no-import' patches/panvk-kbase/README.md || { echo "README missing 0005"; exit 1; }
grep -q 'yo-www' patches/panvk-kbase/README.md || { echo "README lacks source"; exit 1; }
grep -qE 'SOURCE_LICENSE=(MIT|BSD|Apache|X11)' orch/tasks/T380.md || { echo "no compatible SOURCE_LICENSE"; exit 1; }
bash scripts/build-panvk-kbase-glibc.sh > /tmp/T380.build.log 2>&1 || { tail -20 /tmp/T380.build.log; echo "build failed"; exit 1; }
SO=$(find build/panvk-kbase-glibc -name 'libvulkan_panfrost.so' -newer "$P" | head -1)
[ -n "$SO" ] || { echo "no rebuilt .so newer than patch"; exit 1; }
echo PASS
