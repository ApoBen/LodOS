#!/bin/bash
cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
r=$(grep -oP '^RESULT: WIZARD_STEPS=\K[0-9]+ SETTINGS_SECTIONS=[0-9]+ PERSIST_OK=1' orch/tasks/T620.md) || { echo "no RESULT"; exit 1; }
set -- ${r/SETTINGS_SECTIONS=/}; [ "$1" -ge 4 ] && [ "$2" -ge 6 ] || { echo "too small: $r"; exit 1; }
for s in wizard settings; do [ -s docs/screens/T620-$s.png ] || { echo "no $s screenshot"; exit 1; }; done
grep -rqiE "sandbox|yalıtım" android/app/src/main/res/values*/strings.xml || { echo "no flatpak sandbox note"; exit 1; }
(cd android && ./gradlew -q :app:assembleDebug :app:testDebugUnitTest >/dev/null 2>&1) || { echo "build/test fail"; exit 1; }
bash scripts/emu-app-smoke.sh | grep -q "^EMU_SMOKE_OK=1$" || exit 1
grep -rqiE "contribute_level|katkı|diagnostic" android/app/src/main/res/values*/strings.xml || { echo "no contribute slider strings"; exit 1; }
echo PASS
