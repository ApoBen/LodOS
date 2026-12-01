#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
[ -f scripts/phone-phoc-ahb.sh ] || { echo "no script"; exit 1; }
grep -q 0003 scripts/phone-wlroots-build.sh || { echo "phone wlroots build lacks patch 0003"; exit 1; }
ON=$(timeout 30m bash scripts/phone-phoc-ahb.sh on 2>&1) || { tail -60 <<<"$ON"; echo "on rc!=0"; exit 1; }
OFF=$(timeout 30m bash scripts/phone-phoc-ahb.sh off 2>&1) || { tail -60 <<<"$OFF"; echo "off rc!=0"; exit 1; }
tail -12 <<<"$ON"; tail -6 <<<"$OFF"
n=$(grep -oP '^ZC_COUNT=\K[0-9]+' <<<"$ON" || echo 0); [ "${n:-0}" -ge 3 ] || { echo "on: ZC_COUNT $n < 3"; exit 1; }
grep -q '^FALLBACK=0' <<<"$ON" || { echo "on: fell back"; exit 1; }
grep -q '^CRASH=0' <<<"$ON" && grep -q '^CRASH=0' <<<"$OFF" || { echo "crash"; exit 1; }
grep -qiE '^RENDERER=.*(llvmpipe|softpipe|swiftshader)' <<<"$ON" && { echo "software renderer"; exit 1; }
grep -qiE '^RENDERER=.*(zink|mali|panvk)' <<<"$ON" || { echo "renderer not GPU"; exit 1; }
n=$(grep -oP '^ZC_COUNT=\K[0-9]+' <<<"$OFF" || echo 0); [ "${n:-0}" -eq 0 ] || { echo "off: still zero-copy"; exit 1; }
a=$(grep -oP '^FPS_ON=\K[0-9.]+' <<<"$ON"); b=$(grep -oP '^FPS_OFF=\K[0-9.]+' <<<"$OFF")
[ -n "$a" ] && [ -n "$b" ] || { echo "missing FPS"; exit 1; }
python3 -c "import sys;a,b=float('$a'),float('$b');assert a>0 and b>0;print(f'FPS on {a} off {b}')"
for m in on off; do P=docs/screens/T289-zc-$m.png; [ -f $P ] && [ $(( $(date +%s) - $(stat -c %Y $P) )) -lt 7200 ] || { echo "$P missing/stale"; exit 1; }; done
python3 - docs/screens/T289-zc-on.png <<'PY'
import sys,zlib,struct
d=open(sys.argv[1],'rb').read(); assert d[:8]==b'\x89PNG\r\n\x1a\n'
idat=b''.join(d[i+8:i+8+struct.unpack('>I',d[i:i+4])[0]] for i in [j-4 for j in range(len(d)) if d[j:j+4]==b'IDAT'])
raw=zlib.decompress(idat); nz=sum(1 for i in range(0,len(raw),101) if raw[i]>16)
assert nz>len(raw)//101//10, "on screenshot mostly black"
PY
grep -q 'FPS' docs/research/phone-zero-copy.md || { echo "doc lacks FPS table"; exit 1; }
echo PASS
