#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
B=build/pc-guest-gpu/t091-bt.txt
rm -f "$B"
L=build/wlroots-nodrm/libwlroots-0.18.so
if [ ! -s $L ] || [ patches/wlroots/0001-lodos-nodrm-gles2-shm-readback.patch -nt $L ]; then timeout 60m bash scripts/pc-build-wlroots-nodrm-guest.sh >/tmp/T111.wlr.log 2>&1 || { tail -30 /tmp/T111.wlr.log; exit 1; }; fi
PHOC_BT=1 timeout 40m bash scripts/pc-phoc-gles.sh >/tmp/T111.log 2>&1 || true
grep -Eo 'PHOC_RENDERER=.*' /tmp/T111.log | tail -1 || true
[ -s "$B" ] || { tail -30 /tmp/T111.log; echo "no backtrace file"; exit 1; }
if grep -qx 'NO_CRASH' "$B"; then echo "phoc did not crash"; pgrep -f '[v]kb_server|[p]hoc ' && exit 1; echo PASS; exit 0; fi
head -40 "$B"
n=$(grep -cE '^#[0-9]+' "$B" || true); [ "${n:-0}" -ge 3 ] || { echo "too few frames ($n)"; exit 1; }
grep -qiE 'wlroots|phoc|libEGL|libGLES|zink|gallium|dri|vulkan|lodos' "$B" || { echo "no recognizable DSO in stack"; exit 1; }
pgrep -f '[v]kb_server|[p]hoc ' && { echo leftover; exit 1; }
echo PASS
