#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
grep -q "LODOS_KEYSTORE" android/app/build.gradle.kts
[ -f .github/workflows/release.yml ] && grep -q "SHA256SUMS" .github/workflows/release.yml
grep -qE "\\*\\.jks|\\*\\.keystore" .gitignore
(cd android && ./gradlew -q :app:assembleRelease) 
echo PASS
