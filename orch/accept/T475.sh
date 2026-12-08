#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
(cd android && ./gradlew -q :app:testDebugUnitTest --tests "org.lodos.app.setup.*")
grep -q "lodos-complete" android/app/src/main/java/org/lodos/app/setup/HttpRootfsRepo.kt
grep -q "416" android/app/src/main/java/org/lodos/app/setup/HttpRootfsRepo.kt
grep -q "416" android/app/src/test/java/org/lodos/app/setup/HttpRootfsRepoTest.kt
echo PASS
