#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
O=$(timeout 20m bash scripts/phone-desktop-scale-test.sh 2>&1) || { tail -30 <<<"$O"; echo "script failed"; exit 1; }
tail -8 <<<"$O"
s=$(grep -oP '^OUTPUT_SCALE=\K[0-9.]+' <<<"$O"); awk -v s="$s" 'BEGIN{exit !(s>=2 && s<=3.5)}' || { echo "scale $s not in 2..3.5"; exit 1; }
m=$(grep -oP '^MODE=\K\S+' <<<"$O"); v=$(grep -oP '^SURFACE=\K\S+' <<<"$O"); [ -n "$m" ] && [ "$m" = "$v" ] || { echo "mode $m != surface $v"; exit 1; }
b=$(grep -oP '^TOP_BAND_PX=\K[0-9]+' <<<"$O"); [ -n "$b" ] && [ "$b" -le 4 ] || { echo "black top band ${b}px"; exit 1; }
e=$(grep -oP '^TOUCH_MAX_ERR_PX=\K[0-9]+' <<<"$O"); [ -n "$e" ] && [ "$e" -le 8 ] || { echo "touch error ${e}px"; exit 1; }
[ -s docs/screens/T448-desktop.png ] || { echo "no screenshot"; exit 1; }
echo PASS
