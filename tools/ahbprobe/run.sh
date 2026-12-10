#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Push ahbprobe to phone, run as shell uid, pull JSON to docs/research/ahb-dmabuf.json
# Usage: sh tools/ahbprobe/run.sh (no args; needs ahbprobe built first; serial from $ADB_SERIAL/$ANDROID_SERIAL or adb get-serialno)
# Needs: phone
set -e
cd "$(dirname "$0")"
. ../../orch/env.sh
S=${ADB_SERIAL:-${ANDROID_SERIAL:-$(adb get-serialno 2>/dev/null)}}
adb -s $S shell mkdir -p /data/local/tmp/lodos
adb -s $S push ahbprobe /data/local/tmp/lodos/ahbprobe
adb -s $S shell "chmod 755 /data/local/tmp/lodos/ahbprobe && /data/local/tmp/lodos/ahbprobe /data/local/tmp/lodos/ahbprobe.json"
adb -s $S pull /data/local/tmp/lodos/ahbprobe.json ../../docs/research/ahb-dmabuf.json
python3 -I -m json.tool ../../docs/research/ahb-dmabuf.json >/dev/null && echo json ok
