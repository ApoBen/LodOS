#!/bin/bash
cd "$(git rev-parse --show-toplevel)" || exit 1
grep -q '^RESULT: FC_SANS_OK=1 FC_MONO_OK=1 SHOT=1' orch/tasks/T656.md || { echo "no RESULT"; exit 1; }
[ -s docs/screens/T656-bazaar.png ] || { echo "no shot"; exit 1; }
cd android && timeout 30m ./gradlew -q :app:testDebugUnitTest --tests '*BwrapSpawner*' >/tmp/T656.log 2>&1 || { tail -20 /tmp/T656.log; exit 1; }
echo PASS
