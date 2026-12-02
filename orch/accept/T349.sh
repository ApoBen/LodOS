#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
D=docs/research/phone-zero-copy.md
grep -q '^## App session GPU (T349)' $D || { echo "no section"; exit 1; }
grep -qE '^APP_SESSION_GPU: RENDERER=Gsk(GL|Ngl|Vulkan)Renderer CRASH=0' $D || { grep -E '^APP_(SESSION_GPU|GPU_BLOCKER)' $D; echo "not GPU"; exit 1; }
[ -s docs/screens/T349-app-gpu.png ] || { echo "no screenshot"; exit 1; }
cd android && O=$(./gradlew -q testDebugUnitTest 2>&1) || { tail -40 <<<"$O"; exit 1; }
echo PASS
