#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
for f in build/t392/A.log build/t392/B.log; do
  [ -s $f ] && [ $(( $(date +%s) - $(stat -c %Y $f) )) -lt 14400 ] || { echo "$f missing/stale"; exit 1; }
done
grep -q 'zwp_linux_buffer_params' build/t392/A.log || { echo "A not dmabuf"; exit 1; }
grep -q 'zwp_linux_buffer_params' build/t392/B.log && { echo "B used dmabuf"; exit 1; }
grep -c 'wl_surface.*commit' build/t392/A.log | awk '$1<50{print "A few commits";exit 1}'
s=$(sed -n '/^## T392 PC gles2 pacing/,/^## /p' docs/research/phone-zero-copy.md)
for k in PC_A_CB_MS PC_B_CB_MS PC_A_FPS PC_B_FPS; do grep -qE "^$k=[0-9.]+" <<<"$s" || { echo "missing $k"; exit 1; }; done
grep -qE '^VERDICT=(wlroots-gles2|phone-specific) .{10,}' <<<"$s" || { echo "VERDICT missing/bare"; exit 1; }
echo PASS
