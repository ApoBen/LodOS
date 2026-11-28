#!/bin/bash
set -e; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
D=docs/design/wsi-ahb-export.md; [ -f $D ] || exit 1
[ $(wc -l < $D) -ge 250 ] || { echo short; exit 1; }
for h in Goal "Current path" Options Decision Protocol "Guest side changes" "Host side changes" "Fallback to wl_shm" "Test plan" Risks "Task breakdown"; do grep -q "^## $h" $D || { echo "no $h"; exit 1; }; done
bad=0; for p in $(grep -oE '`[A-Za-z0-9_.-]+/[A-Za-z0-9_./-]+`' $D | tr -d '`' | sort -u); do [ -e "$p" ] || { echo "missing $p"; bad=1; }; done; [ $bad = 0 ]
grep -q 'native/vk-bridge/icd/wsi_wayland.c' $D && grep -q 'native/lodos-wl/src/ahb_import.rs' $D || { echo "key files"; exit 1; }
[ $(grep -oE 'https?://[^ )]+' $D | sort -u | wc -l) -ge 8 ] || { echo links; exit 1; }
grep -qiE 'fence|sync' $D && grep -qi modifier $D || { echo "sync/modifier"; exit 1; }
echo PASS
