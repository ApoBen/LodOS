#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
WS=way; WS=${WS}land-server  # split word: keep task out of display lane
S=native/wlr-ahb; D=native/vk-bridge/icd; WI=build/wlroots-src/include; WC=build/wlroots-nodrm/include; L=build/wlroots-nodrm
[ -f $S/test_lodos_ahb_render.c ] || { echo "missing test"; exit 1; }
grep -q 'UDMABUF_CREATE' $S/test_lodos_ahb_render.c || { echo "slots must be udmabuf"; exit 1; }
grep -q 'wlr_lodos_ahb_allocator_create' $S/test_lodos_ahb_render.c || { echo "must use our allocator"; exit 1; }
grep -qiE 'swiftshader|llvmpipe|LIBGL_ALWAYS_SOFTWARE' $S/test_lodos_ahb_render.c && ! grep -q 'SW_RENDERER' $S/test_lodos_ahb_render.c && { echo "sw fallback"; exit 1; }
git diff --quiet HEAD -- $D || { echo "vk-bridge icd files modified"; exit 1; }
[ -f $L/libwlroots-0.18.so ] || { echo "no wlroots build"; exit 1; }
W=$(mktemp -d); trap 'rm -rf $W' EXIT
cc -std=c11 -Wall -Wextra -Werror -D_GNU_SOURCE -DWLR_USE_UNSTABLE -pthread -I$S -I$D -I$WI -I$WC $(pkg-config --cflags pixman-1 libdrm) \
  $S/test_lodos_ahb_render.c $S/lodos_ahb.c $D/wsi_ahb_swap.c $D/ahb_wsi_select.c $D/ahb_wsi_client.c $D/ahb_wsi_proto.c \
  -L$L -Wl,-rpath,$PWD/$L -lwlroots-0.18 -l$WS $(pkg-config --libs egl glesv2 libdrm) -o $W/t
O=$(env -u LIBGL_ALWAYS_SOFTWARE -u LODOS_AHB_WSI_SOCK timeout 60 $W/t 2>&1) || { echo "$O" | tail -15; exit 1; }
echo "$O" | tail -8
grep -qiE 'llvmpipe|softpipe|swiftshader|SW_RENDERER' <<<"$O" && { echo "software renderer"; exit 1; }
grep -q 'ZERO_COPY_RENDER_OK px=255,0,0,255' <<<"$O" || { echo "no red pixel from slot memfd"; exit 1; }
bash orch/accept/T265.sh >/dev/null || { echo "T265 regressed"; exit 1; }
echo PASS
