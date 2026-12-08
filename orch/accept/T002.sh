#!/bin/bash
set -e
source /mnt/SSD/LodOS/orch/env.sh
cd /mnt/SSD/LodOS/android
./gradlew -q assembleDebug
apk=app/build/outputs/apk/play/debug/app-play-debug.apk; test -f $apk
D="adb"
$D install -r $apk
$D shell am force-stop org.lodos.app
$D logcat -c
$D shell am start -W -n org.lodos.app/.MainActivity
sleep 3
$D shell pidof org.lodos.app
! $D logcat -d -b crash | grep -q org.lodos.app
echo PASS
