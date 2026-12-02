#!/bin/bash
set -e; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
grep -rq 'GPU_DRIVER source=' android/app/src/main/java || { echo "no GPU_DRIVER log"; exit 1; }
grep -q 'panvk-kbase-glibc' android/app/build.gradle.kts || { echo "no default panvkDir"; exit 1; }
grep -rlq 'GPU_DRIVER\|resetToBundled\|ResetToBundled' android/app/src/test || { echo "no JVM test"; exit 1; }
cd android && ./gradlew -q testDebugUnitTest >/tmp/T383.gradle.log 2>&1 || { tail -30 /tmp/T383.gradle.log; exit 1; }
echo PASS
