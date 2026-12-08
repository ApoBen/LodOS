#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
bash scripts/check-patches.sh >/tmp/T120.chk.log 2>&1 || { tail -20 /tmp/T120.chk.log; exit 1; }
L=build/wlroots-nodrm/libwlroots-0.18.so
if [ ! -s $L ] || [ $(ls patches/wlroots/0001-lodos-nodrm-gles2-*.patch) -nt $L ] || [ scripts/pc-build-wlroots-nodrm-guest.sh -nt $L ]; then timeout 60m bash scripts/pc-build-wlroots-nodrm-guest.sh >/tmp/T120.wlr.log 2>&1 || { tail -30 /tmp/T120.wlr.log; exit 1; }; fi
rm -f docs/screens/T120-*.png
# A: pixman control
LODOS_PHOC_RENDERER=pixman OUT_PNG=docs/screens/T120-pixman.png timeout 20m bash scripts/pc-phoc-gles.sh >/tmp/T120.pix.log 2>&1 || { tail -40 /tmp/T120.pix.log; exit 1; }
grep -q 'PHOC_RENDERER=pixman' /tmp/T120.pix.log
# B: gles2/zink with test-clear probe
LODOS_NODRM_TESTCLEAR=1 OUT_PNG=docs/screens/T120-gles.png timeout 20m bash scripts/pc-phoc-gles.sh >/tmp/T120.gl.log 2>&1 || true
P=build/pc-guest-gpu/t091-phoc.log
grep -E 'LODOS_NODRM (testclear|fbo status)' $P | head -5 || { echo "no testclear probe line"; tail -30 /tmp/T120.gl.log; exit 1; }
grep -q 'LODOS_NODRM testclear frame=1' $P
python3 -I - docs/screens/T120-pixman.png <<'PY'
import sys,struct,zlib
d=open(sys.argv[1],'rb').read(); assert d[:8]==b'\x89PNG\r\n\x1a\n'
i=8;idat=b''
while i<len(d):
  n=struct.unpack('>I',d[i:i+4])[0];t=d[i+4:i+8]
  if t==b'IDAT': idat+=d[i+8:i+8+n]
  i+=12+n
raw=zlib.decompress(idat); s=raw[::101]; nz=sum(1 for b in s if b); print('pixman nonzero', nz, len(s)); assert nz>len(s)*0.05,'pixman black'
PY
pgrep -f '[v]kb_server|[p]hoc ' && { echo leftover; exit 1; }
echo PASS
