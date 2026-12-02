#!/bin/bash
set -e; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
! adb shell "run-as org.lodos.app grep -qx 'Package: anicraft' files/rootfs/var/lib/dpkg/status" || { echo "anicraft still installed"; exit 1; }
! adb shell run-as org.lodos.app ls files/rootfs/usr/share/applications/ai.storyteller.anicraft.desktop >/dev/null 2>&1 || { echo "desktop file remains"; exit 1; }
echo PASS
