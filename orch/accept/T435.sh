#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
M=android/app/src/main/AndroidManifest.xml; D=android/app/src/debug/AndroidManifest.xml
grep -q WineLauncherActivity "$D" || { echo "not in debug manifest"; exit 1; }
! grep -q WineLauncherActivity "$M" || { echo "must NOT be in main manifest"; exit 1; }
grep -qE '^ROOT_CAUSE=.{30,}' orch/tasks/T435.md || { echo "no ROOT_CAUSE"; exit 1; }
O=$(timeout 15m bash scripts/phone-wx-domains.sh 2>&1) || { tail -30 <<<"$O"; echo "script failed"; exit 1; }
tail -12 <<<"$O"
grep -qE '^APP_DOMAIN=u:r:untrusted_app' <<<"$O" || { echo "app run not in untrusted_app domain"; exit 1; }
grep -qE '^RUNAS_DOMAIN=u:r:runas_app' <<<"$O" || { echo "no runas baseline"; exit 1; }
grep -qE '^APP_CASE_A=[A-Za-z]+' <<<"$O" && grep -qE '^RUNAS_CASE_A=[A-Za-z]+' <<<"$O" || { echo "missing case a results"; exit 1; }
if grep -qE '^APP_CASE_A=ok' <<<"$O"; then grep -qE '^APP_WINEBOOT_PROT_ERR=[0-9]+' <<<"$O" || { echo "case a ok but no wineboot run"; exit 1; }; fi
echo PASS
