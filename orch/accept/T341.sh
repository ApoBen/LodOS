#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
grep -q 'GDK_DEBUG=no-portals' android/app/src/main/java/org/lodos/app/session/GuestSessionService.kt || { echo "env missing"; exit 1; }
grep -rq 'no-portals' android/app/src/test || { echo "test missing"; exit 1; }
grep -q "no_portals" scripts/phone-app-startup.sh || { echo "matrix case missing"; exit 1; }
cd android && O=$(./gradlew -q testDebugUnitTest 2>&1) || { tail -40 <<<"$O"; exit 1; }
echo PASS
