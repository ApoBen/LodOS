#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
grep -rqE 'setFrameRate|preferredDisplayModeId' android/app/src/main/java || { echo "no frame rate request"; exit 1; }
grep -rqi 'choreographer' native/lodos-wl/src android/app/src/main/java || { echo "no vsync pacing"; exit 1; }
! grep -q 'refresh: 60_000' native/lodos-wl/src/lib.rs || { echo "refresh still hardcoded"; exit 1; }
S=$(sed -n '/^## 120 Hz + power T353/,$p' docs/research/phone-zero-copy.md)
for k in REFRESH_HZ SCROLL_FPS IDLE_FRAMES_60S MA_IDLE MA_SCROLL MA_ANDROID_IDLE; do grep -qE "$k=[0-9]+" <<<"$S" || { echo "missing $k"; exit 1; }; done
[ $(grep -oE 'IDLE_FRAMES_60S=[0-9]+' <<<"$S" | head -1 | cut -d= -f2) -le 120 ] || { echo "idle not quiet"; exit 1; }
echo PASS
