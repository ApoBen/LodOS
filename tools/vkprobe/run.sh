#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Push vkprobe to phone, run, pull JSON to docs/research/mali-g720-vk.json
# Usage: tools/vkprobe/run.sh (no args; serial via $ADB_SERIAL or $ANDROID_SERIAL)
# Needs: phone (adb) + built vkprobe (run build.sh first)
set -e
cd "$(dirname "$0")"
. ../../orch/env.sh
S=${ADB_SERIAL:-${ANDROID_SERIAL:-$(adb get-serialno 2>/dev/null)}}
adb -s $S shell mkdir -p /data/local/tmp/lodos
adb -s $S push vkprobe /data/local/tmp/lodos/vkprobe
adb -s $S shell "chmod 755 /data/local/tmp/lodos/vkprobe && /data/local/tmp/lodos/vkprobe /data/local/tmp/lodos/vkprobe.json"
adb -s $S pull /data/local/tmp/lodos/vkprobe.json ../../docs/research/mali-g720-vk.json
python3 -I -m json.tool ../../docs/research/mali-g720-vk.json >/dev/null && echo json ok
