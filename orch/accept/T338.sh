#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
grep -rq 'PROOT_FAST_FSTAT' android/app/src/main/java || { echo "no env wiring"; exit 1; }
T=$(grep -rl 'PROOT_FAST_FSTAT' android/app/src/test/java | head -1); [ -n "$T" ] || { echo "no test"; exit 1; }
grep -q 'FastFstat' <<<"$T" || { echo "test class name lacks FastFstat"; exit 1; }
grep -q 'patches/proot' scripts/build-proot.sh || { echo "aarch64 build does not apply patches"; exit 1; }
cd android
O=$(timeout 30m ./gradlew -q testDebugUnitTest --tests '*FastFstat*' 2>&1) || { tail -40 <<<"$O"; echo "fastfstat tests fail"; exit 1; }
O=$(timeout 40m ./gradlew -q testDebugUnitTest 2>&1) || { tail -40 <<<"$O"; echo "unit tests fail"; exit 1; }
echo PASS
