#!/bin/bash
set -e; set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
[ -n "${TABLET_SERIAL:-}" ] || { echo "no TABLET_SERIAL"; exit 1; }
[ -f scripts/tablet-phoc-gpu.sh ] || { echo "no script"; exit 1; }
O=$(TABLET_SERIAL=$TABLET_SERIAL timeout 30m bash scripts/tablet-phoc-gpu.sh 2>&1) || { tail -60 <<<"$O"; echo "script rc!=0"; exit 1; }
tail -30 <<<"$O"
R=$(sed -n 's/^PHOC_GL_RENDERER=//p' <<<"$O" | tail -1); echo "renderer=$R"
grep -qi 'zink' <<<"$R" || { echo "renderer not zink"; exit 1; }
grep -qiE 'turnip|adreno' <<<"$R" || { echo "renderer not Turnip/Adreno"; exit 1; }
grep -qiE 'llvmpipe|softpipe|swiftshader|lavapipe' <<<"$R" && { echo "software renderer"; exit 1; }
P=docs/screens/T186-tablet-phoc-gpu.png
[ -f $P ] || { echo "png missing"; exit 1; }
[ $(( $(date +%s) - $(stat -c %Y $P) )) -lt 3600 ] || { echo "png stale"; exit 1; }
S=$(python3 - "$P" <<'PY'
import sys,zlib,struct
d=open(sys.argv[1],'rb').read(); assert d[:8]==b'\x89PNG\r\n\x1a\n'
i=8; idat=b''; w=h=ct=0
while i<len(d):
    n=struct.unpack('>I',d[i:i+4])[0]; t=d[i+4:i+8]; c=d[i+8:i+8+n]
    if t==b'IHDR': w,h,bd,ct=struct.unpack('>IIBB',c[:10])
    if t==b'IDAT': idat+=c
    i+=12+n
raw=zlib.decompress(idat); bpp={2:3,6:4,0:1}[ct]; st=w*bpp; prev=bytearray(st); vals=[]; p=0
for y in range(h):
    f=raw[p]; row=bytearray(raw[p+1:p+1+st]); p+=1+st
    for x in range(st):
        a=row[x-bpp] if x>=bpp else 0; b=prev[x]; c=prev[x-bpp] if x>=bpp else 0
        if f==1: row[x]=(row[x]+a)&255
        elif f==2: row[x]=(row[x]+b)&255
        elif f==3: row[x]=(row[x]+(a+b)//2)&255
        elif f==4:
            pa,pb,pc=abs(b-c),abs(a-c),abs(a+b-2*c); row[x]=(row[x]+(a if pa<=pb and pa<=pc else b if pb<=pc else c))&255
    prev=row
    if y%8==0: vals+= [row[x] for x in range(0,st,bpp*8)]
m=sum(vals)/len(vals); print(round((sum((v-m)**2 for v in vals)/len(vals))**0.5,2))
PY
); echo "stddev=$S"
awk -v s="$S" 'BEGIN{exit !(s>5)}' || { echo "png flat/black"; exit 1; }
grep -q '## phoc GPU (T186)' docs/research/turnip-tablet.md || { echo "no doc section"; exit 1; }
echo PASS
