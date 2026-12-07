#!/bin/bash
set -e; set -o pipefail; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
! grep -rlw krita scripts/phone-gpu-safety.sh >/dev/null || { echo "safety test still uses krita"; exit 1; }
d=$(adb shell "run-as org.lodos.app ls files/rootfs/usr/share/applications" 2>&1) || { echo "phone not reachable"; exit 1; }
! grep -q '^org.kde.krita.desktop' <<<"$d" || { echo "krita still installed"; exit 1; }
bash orch/accept/T453.sh
