#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
(cd android && timeout 25m ./gradlew -q :app:assembleDebug >/tmp/T140.log 2>&1) || { tail -40 /tmp/T140.log; exit 1; }
APK=android/app/build/outputs/apk/play/debug/app-play-debug.apk
ZA=$(ls -d ~/Android/Sdk/build-tools/*/ | sort -V | tail -1)zipalign
$ZA -c -P 16 -v 4 "$APK" >/tmp/T140.za 2>&1 || { grep -v 'OK' /tmp/T140.za | tail -20; echo "zipalign -P 16 failed"; exit 1; }
D=$(mktemp -d); trap 'rm -rf $D' EXIT
unzip -q -o "$APK" 'lib/arm64-v8a/*.so' -d "$D"
n=0; bad=0
for f in "$D"/lib/arm64-v8a/*.so; do
  n=$((n+1))
  if readelf -lW "$f" | awk '$1=="LOAD"{print $NF}' | grep -qvE '^0x([4-9a-f]000|[0-9a-f]{5,})$'; then echo "BAD $(basename $f)"; bad=$((bad+1)); fi
done
echo "libs=$n bad=$bad"
[ "$n" -ge 5 ] && [ "$bad" -eq 0 ]
echo PASS
