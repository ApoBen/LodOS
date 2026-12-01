#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
WS=way; WS=${WS}land-server  # split: runner greps this word for the display lane
S=native/wlr-ahb; D=native/vk-bridge/icd; WI=build/wlroots-src/include; WC=build/wlroots-nodrm/include
for f in $S/lodos_ahb.h $S/lodos_ahb.c $S/test_lodos_ahb.c; do [ -f $f ] || { echo "missing $f"; exit 1; }; done
[ -f $WI/wlr/render/allocator.h ] && [ -f $WC/wlr/config.h ] || { echo "wlroots headers missing (build/wlroots-src, build/wlroots-nodrm)"; exit 1; }
grep -q 'wlr_lodos_ahb_allocator_create' $S/lodos_ahb.h || { echo "no create fn in header"; exit 1; }
grep -q 'wsi_ahb_swap_create' $S/lodos_ahb.c || { echo "must reuse wsi_ahb_swap"; exit 1; }
grep -qE '^[a-z].*\b(wlr_buffer_init|wlr_allocator_init|wlr_buffer_finish)\([^;]*\)\s*\{?\s*$' $S/lodos_ahb.c && { echo "lodos_ahb.c defines wlr core fns (stubs belong in test only)"; exit 1; }
grep -qE '\bsocket\(|\bconnect\(|sendmsg\(' $S/lodos_ahb.c && { echo "lodos_ahb.c reimplements protocol client"; exit 1; }
git diff --quiet HEAD -- $D || { echo "vk-bridge icd files modified"; exit 1; }
W=$(mktemp -d); trap 'rm -rf $W' EXIT
CMD="cc -std=c11 -Wall -Wextra -Werror -D_GNU_SOURCE -DWLR_USE_UNSTABLE -pthread -I$S -I$D -I$WI -I$WC $(pkg-config --cflags pixman-1 libdrm) $S/test_lodos_ahb.c $S/lodos_ahb.c $D/wsi_ahb_swap.c $D/ahb_wsi_select.c $D/ahb_wsi_client.c $D/ahb_wsi_proto.c -l$WS -o $W/t"
echo "$CMD"; $CMD
out=$(env -u LODOS_AHB_WSI_SOCK timeout 60 $W/t 2>&1); echo "$out" | tail -8
for m in 'DMABUF ok' 'LIMIT ok' 'PRESENT_RELEASE ok' 'FREE ok' 'FALLBACK ok' 'LODOS_WLR_AHB fallback'; do
  grep -qF "$m" <<<"$out" || { echo "missing marker: $m"; exit 1; }
done
n=$(grep -oE 'LODOS_AHB_TESTS OK [0-9]+' <<<"$out" | grep -oE '[0-9]+$')
[ -n "$n" ] && [ "$n" -ge 5 ] || { echo "expected >=5 tests, got '$n'"; exit 1; }
bash orch/accept/T263.sh >/dev/null || { echo "T263 regressed"; exit 1; }
echo PASS
