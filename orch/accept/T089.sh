#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
rm -f docs/screens/T089-*.png
# rebuild patched wlroots if patch/build script newer than lib (T097: stale lib kept old assert)
L=build/wlroots-nodrm/libwlroots-0.18.so
if [ ! -s $L ] || [ $(ls patches/wlroots/0001-lodos-nodrm-gles2-*.patch) -nt $L ] || [ scripts/pc-build-wlroots-nodrm-guest.sh -nt $L ]; then timeout 60m bash scripts/pc-build-wlroots-nodrm-guest.sh >/tmp/T089.wlr.log 2>&1 || { tail -30 /tmp/T089.wlr.log; exit 1; }; fi
timeout 40m bash scripts/pc-phoc-gles.sh >/tmp/T089.log 2>&1 || { tail -40 /tmp/T089.log; exit 1; }
r=$(grep -Eo 'PHOC_RENDERER=.*' /tmp/T089.log | tail -1); echo "$r"
echo "$r" | grep -qi 'zink' || { echo "phoc not on zink"; exit 1; }
echo "$r" | grep -qiE 'llvmpipe|softpipe|pixman|swiftshader|lavapipe' && { echo "software renderer"; exit 1; }
grep -qi 'Cannot create GLES2 renderer' /tmp/T089.log && { echo "gles2 creation failed"; exit 1; }
python3 -I - docs/screens/T089-phoc-gles.png <<'PY'
import sys,struct,zlib
d=open(sys.argv[1],'rb').read(); assert d[:8]==b'\x89PNG\r\n\x1a\n'
i=8;idat=b''
while i<len(d):
  n=struct.unpack('>I',d[i:i+4])[0];t=d[i+4:i+8]
  if t==b'IDAT': idat+=d[i+8:i+8+n]
  i+=12+n
raw=zlib.decompress(idat); s=raw[::101]; nz=sum(1 for b in s if b); assert nz>len(s)*0.05,'black'
PY
ls patches/wlroots/*.patch >/dev/null
grep -qiE 'upstream' patches/wlroots/README.md
pgrep -f '[v]kb_server|[p]hoc ' && { echo leftover; exit 1; }
echo PASS
