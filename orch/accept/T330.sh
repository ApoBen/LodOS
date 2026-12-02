#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
S=android/app/src/main/java/org/lodos/app/session/GuestSessionService.kt
for k in 'GTK_A11Y=none' 'NO_AT_BRIDGE=1' 'GIO_USE_VFS=local' 'GSK_RENDERER=\$\{LODOS_GSK_RENDERER:-cairo\}'; do
  grep -rqE "$k" android/app/src/main/java/org/lodos/app/session/ || { echo "missing $k"; exit 1; }; done
T=$(grep -rlE 'GSK_RENDERER|NO_AT_BRIDGE' android/app/src/test/java/org/lodos/app/session/ | head -1); [ -n "$T" ] || { echo "no test"; exit 1; }
C=$(basename "$T" .kt)
source orch/env.sh >/dev/null 2>&1 || true
cd android && O=$(timeout 30m ./gradlew -q testDebugUnitTest --tests "*$C*" --tests "*SessionControllerTest*" 2>&1) || { tail -40 <<<"$O"; echo "tests fail"; exit 1; }
echo PASS
