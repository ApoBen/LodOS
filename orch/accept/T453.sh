#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
O=$(timeout 25m bash scripts/phone-gpu-safety.sh 2>&1) || { tail -30 <<<"$O"; echo "safety script failed"; exit 1; }
grep -E '^(SYS_ANR|SCREENCAP_MAX_MS|SCREENCAP_FAIL|GPU_LOAD_S|DRIVER_SHA)=' <<<"$O"
v(){ grep -oP "^$1=\K[0-9]+" <<<"$O" | tail -1; }
a=$(v SYS_ANR); m=$(v SCREENCAP_MAX_MS); f=$(v SCREENCAP_FAIL); g=$(v GPU_LOAD_S)
[ -n "$g" ] && [ "$g" -ge 180 ] || { echo "GPU load ${g:-none}s < 180"; exit 1; }
[ "$a" = 0 ] || { echo "system ANR=$a"; exit 1; }
grep -q "^COMPOSITOR_RESTART_OK=1" <<<"$O" || { echo "compositor not restarted after crash"; exit 1; }
[ "$f" = 0 ] && [ -n "$m" ] && [ "$m" -le 2000 ] || { echo "SF stall: fail=$f max=${m}ms"; exit 1; }
grep -q 'GPU_WATCHDOG' native/lodos-wl/src/*.rs android/app/src/main/java -r || { echo "no GPU watchdog"; exit 1; }
[ -s docs/research/phone-gpu-safety.md ] || { echo "no A/B doc"; exit 1; }
z=$(timeout 15m bash scripts/phone-app-zc.sh 2>&1 | grep -oP '^FPS_APP=\K[0-9]+' | tail -1)
[ -n "$z" ] && [ "$z" -ge 100 ] || { echo "zero-copy FPS regressed: ${z:-none}"; exit 1; }
echo PASS
