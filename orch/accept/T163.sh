#!/bin/bash
# uses pc-desktop/wayland -> runner claims pcdisplay
set -e; set -o pipefail
cd /mnt/SSD/LodOS
O=$(WAYLAND_DISPLAY=wayland-1 XDG_RUNTIME_DIR=/run/user/1000 DISPLAY=:0 timeout 50m bash scripts/pc-glmark2.sh 2>&1) || { echo "$O" | tail -30; exit 1; }
grep -E '^(NATIVE|ZINK)_(RENDERER|SCORE):' <<<"$O"
grep -qiE '^NATIVE_RENDERER:.*(arc|a750|intel)' <<<"$O" || { echo "native renderer wrong"; exit 1; }
grep -qiE '^ZINK_RENDERER:.*zink' <<<"$O" || { echo "zink renderer wrong"; exit 1; }
! grep -qiE '^(NATIVE|ZINK)_RENDERER:.*(llvmpipe|softpipe)' <<<"$O" || { echo sw; exit 1; }
for k in NATIVE ZINK; do s=$(grep -oE "^${k}_SCORE: *[0-9]+" <<<"$O" | grep -oE '[0-9]+$'); [ "${s:-0}" -ge 100 ] || { echo "$k score low: $s"; exit 1; }; done
test -s docs/research/glmark2-compare.md
echo PASS
