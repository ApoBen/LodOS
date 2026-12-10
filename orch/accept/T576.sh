#!/bin/bash
# resource: runs ./gradlew (gradle lane)
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
for f in android/winlator/src/main/java/app/gamenative/data/SteamApp.kt android/winlator/src/main/java/app/gamenative/data/SteamLicense.kt android/winlator/src/main/java/app/gamenative/data/EncryptedAppTicket.kt android/winlator/src/main/java/app/gamenative/service/SteamService.kt; do
  test -f "$f" || { echo "missing $f"; exit 1; }
done
cd android && ./gradlew -q :app:assembleDebug >/tmp/t576.log 2>&1 || { tail -30 /tmp/t576.log; echo FAIL; exit 1; }
echo PASS
