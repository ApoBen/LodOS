#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
bash scripts/check-patches.sh >/tmp/T128.chk.log 2>&1 || { tail -20 /tmp/T128.chk.log; exit 1; }
L=build/wlroots-nodrm/libwlroots-0.18.so
if [ ! -s $L ] || [ $(ls patches/wlroots/0001-lodos-nodrm-gles2-*.patch) -nt $L ] || [ scripts/pc-build-wlroots-nodrm-guest.sh -nt $L ]; then timeout 60m bash scripts/pc-build-wlroots-nodrm-guest.sh >/tmp/T128.wlr.log 2>&1 || { tail -30 /tmp/T128.wlr.log; exit 1; }; fi
rm -f docs/screens/T128-*.png
LODOS_NODRM_SCENE_PROBE=1 PC_RENDER_WAIT=150 OUT_PNG=docs/screens/T128-gles.png timeout 20m bash scripts/pc-phoc-gles.sh >/tmp/T128.gl.log 2>&1 || true
P=build/pc-guest-gpu/t091-phoc.log
test -s $P || { echo "no phoc log"; tail -30 /tmp/T128.gl.log; exit 1; }
grep -E 'LODOS_NODRM (texture upload|texture draw|texture readback|draw readback|rect readback|pass draws|shm commit)' $P | cut -c1-400 | head -300 > orch/logs/T128.probe.txt || true
for k in 'texture readback' 'draw readback' 'rect readback'; do grep -q "LODOS_NODRM $k" orch/logs/T128.probe.txt || { echo "missing probe: $k"; tail -30 /tmp/T128.gl.log; exit 1; }; done
n=$(grep -c 'LODOS_NODRM shm commit' orch/logs/T128.probe.txt || true); echo "shm commits=$n"; [ "$n" -ge 3 ]  # review52: phoc renders only on damage; idle scene stops at ~5 frames
head -40 orch/logs/T128.probe.txt
pgrep -f '[v]kb_server|[p]hoc ' && { echo leftover; exit 1; }
echo PASS
