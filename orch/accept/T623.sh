#!/bin/bash
cd "$(git rev-parse --show-toplevel)"
n=$(grep -hE '<string name="(app_name|anticheat_warning_message|custom_game_import_dialog_message)"' android/winlator/src/main/res/values/strings.xml | grep -c GameNative)
[ "$n" = 0 ] || { echo "GameNative still user-visible ($n)"; exit 1; }
[ -s docs/PRIVACY.md ] && [ -s docs/screens/T623-about.png ] || { echo "privacy/about missing"; exit 1; }
source orch/env.sh; (cd android && ./gradlew -q :app:assembleDebug >/dev/null 2>&1) || { echo "build fail"; exit 1; }
echo PASS
