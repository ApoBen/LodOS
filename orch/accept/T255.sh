#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
SRC=native/vk-bridge; D=$SRC/icd; VKH=third_party/src/Vulkan-Headers
WS=$(ls $D/wsi_w*.c | grep -v ahb)
[ -f $D/ahb_wsi_unity.c ] || { echo "no unity"; exit 1; }
for f in ahb_wsi_proto.c ahb_wsi_client.c ahb_wsi_select.c wsi_ahb_swap.c; do grep -q "#include \"$f\"" $D/ahb_wsi_unity.c || { echo "unity misses $f"; exit 1; }; done
grep -q '#include "ahb_wsi_unity.c"' $D/icd.c || { echo "icd.c not including unity"; exit 1; }
grep -q 'wsi_ahb_swap_create(' $WS || { echo "create not hooked"; exit 1; }
grep -q 'wsi_ahb_swap_destroy(' $WS || { echo "destroy not hooked"; exit 1; }
for s in scripts/guest-vkicd-test.sh scripts/guest-vkwork-test.sh; do grep -qF '"$SRC"/icd/*.[ch]' $s || { echo "$s does not copy icd/*.[ch]"; exit 1; }; done
[ -f "$VKH/registry/vk.xml" ] || { echo "missing Vulkan-Headers"; exit 1; }
W=$(mktemp -d); trap 'rm -rf $W' EXIT
python3 $SRC/gen/gen.py $VKH/registry/vk.xml $SRC/gen/cmds_icd.txt $W/gen >/dev/null
gcc -std=c11 -O2 -g -Wall -Wextra -Werror -fPIC -shared -Wl,--version-script=$D/icd.map \
  -I $VKH/include -I $SRC/gen -I $W/gen -I $SRC/client \
  $D/icd.c $SRC/client/vkbc.c $W/gen/vkb_rpc_common.c $W/gen/vkb_rpc_client.c $SRC/transport/ring.c $SRC/transport/sock.c \
  -lpthread -ldl -o $W/libvulkan_lodos.so 2>&1 | tail -20
[ -f $W/libvulkan_lodos.so ] || { echo "icd build failed"; exit 1; }
ex=$(nm -D --defined-only $W/libvulkan_lodos.so | awk '{print $3}' | sort | tr '\n' ' ')
echo "exports: $ex"
[ "$ex" = "vk_icdGetInstanceProcAddr vk_icdGetPhysicalDeviceProcAddr vk_icdNegotiateLoaderICDInterfaceVersion " ] || { echo "export set changed"; exit 1; }
grep -q wsi_ahb_swap_create <<<"$(nm $W/libvulkan_lodos.so)" || { echo "helper not linked"; exit 1; }
# standalone unit tests still pass
cc -std=c11 -Wall -Wextra -Werror -D_GNU_SOURCE -pthread -I$D $SRC/tests/test_wsi_ahb_swap.c $D/wsi_ahb_swap.c $D/ahb_wsi_select.c $D/ahb_wsi_client.c $D/ahb_wsi_proto.c -o $W/t
grep -qE 'WSI_AHB_SWAP_TESTS OK [0-9]+' <<<"$(timeout 60 $W/t 2>&1)" || { echo "swap tests regressed"; exit 1; }
echo PASS
