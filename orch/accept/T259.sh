#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
WS=native/vk-bridge/icd/wsi_wayland.c
B=$(awk '/^static VkResult wsi_present_one\(/{f=1} f{print} f&&/^}/{exit}' $WS)
[ -n "$B" ] || { echo "wsi_present_one not found"; exit 1; }
for c in wsi_ahb_swap_acquire wsi_ahb_swap_write wsi_ahb_swap_present 'path=ahb_mirror' 'ahb mirror err='; do
  grep -qF "$c" <<<"$B" || { echo "present misses $c"; exit 1; }; done
grep -qF 'memcpy((uint8_t *)sc->shm_ptr' <<<"$B" || { echo "shm path removed"; exit 1; }
grep -qF 'wl_surface.commit' <<<"$B" || { echo "shm commit removed"; exit 1; }
# acquire must come before the shm memcpy
a=$(grep -n 'wsi_ahb_swap_acquire' <<<"$B" | head -1 | cut -d: -f1); m=$(grep -n 'memcpy((uint8_t \*)sc->shm_ptr' <<<"$B" | head -1 | cut -d: -f1)
[ "$a" -lt "$m" ] || { echo "ahb mirror must precede shm memcpy"; exit 1; }
# T255 build + export + unit-test checks still hold
bash orch/accept/T255.sh
