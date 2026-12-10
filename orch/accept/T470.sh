#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
python3 - <<PY
import re,sys
m=open("android/app/src/main/AndroidManifest.xml").read()+open("android/app/src/debug/AndroidManifest.xml").read()
bad=[]
for tag in re.findall(r"<(?:activity|service|receiver)[^>]*>",m,re.S):
    if "exported=\"true\"" in tag and "android.permission.DUMP" not in tag and "MainActivity" not in tag:
        bad.append(re.search(r"name=\"([^\"]+)\"",tag).group(1))
print("unprotected exported:",bad); sys.exit(1 if bad else 0)
PY
! grep -n "RECEIVER_EXPORTED" android/app/src/main/java/org/lodos/app/DisplayActivity.kt
(cd android && ./gradlew -q :app:testDebugUnitTest)
bash scripts/emu-app-smoke.sh | grep -q "^EMU_SMOKE_OK=1$"
echo PASS
