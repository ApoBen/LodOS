#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
O=$(bash tests/orch/keeper-flag-test.sh 2>&1) || { tail -20 <<<"$O"; echo "test failed"; exit 1; }
for k in WORK_IDLE=0 WORK_PHONE=1 WORK_PC=0; do grep -qx "$k" <<<"$O" || { echo "missing $k"; exit 1; }; done
grep -q 'is-active -q lodos.service' orch/phone/watch.sh && ! grep -q 'state/running' orch/phone/watch.sh && { echo "watch.sh still keyed on lodos.service only"; exit 1; }
grep -q "topResumedActivity.\*DisplayActivity' || am start" orch/phone/keeper.sh && { echo "keeper.sh still exempts only DisplayActivity"; exit 1; }
bash -n orch/phone/watch.sh && sh -n orch/phone/keeper.sh
echo PASS
