#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
test -x scripts/ci-native.sh || { echo "ci-native.sh missing/not exec"; exit 1; }
python3 -c 'import yaml,sys; d=yaml.safe_load(open(".github/workflows/ci.yml")); j=d["jobs"]; assert "native" in j and "jvm" in j, j.keys(); s=str(j); assert "ci-native.sh" in s and "testDebugUnitTest" in s' || { echo "ci.yml bad"; exit 1; }
O=$(timeout 40m bash scripts/ci-native.sh 2>&1) || { echo "$O" | tail -30; echo "ci-native rc!=0"; exit 1; }
grep -E '^(CRATE|SKIP|CI-NATIVE)' <<<"$O"
n=$(grep -cE '^CRATE \S+ PASS tests=[1-9]' <<<"$O" || true)
[ "$n" -ge 4 ] || { echo "only $n crates PASS with tests>0"; exit 1; }
! grep -qE '^CRATE \S+ FAIL' <<<"$O" || { echo "crate FAIL"; exit 1; }
grep -q '^CI-NATIVE PASS' <<<"$O" || { echo "no final PASS"; exit 1; }
grep -qi '^#\+ *Tests' README.md || { echo "README Tests section missing"; exit 1; }
echo PASS
