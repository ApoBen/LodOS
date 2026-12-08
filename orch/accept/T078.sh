#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
cmake -S native/lodos-fg -B build/lodos-fg -DCMAKE_BUILD_TYPE=Release >/tmp/T078.cmake.log 2>&1 || { tail -20 /tmp/T078.cmake.log; exit 1; }
cmake --build build/lodos-fg -j8 >/tmp/T078.build.log 2>&1 || { tail -20 /tmp/T078.build.log; exit 1; }
rm -f /tmp/T078-*.png
run() { LODOS_FG=1 LODOS_FG_PRESET=balanced LODOS_FG_MODE=$1 LODOS_FG_DUMP=/tmp/T078-$1.png LODOS_FG_DUMP_FRAME=10 \
  VK_LAYER_PATH="$PWD/build/lodos-fg" VK_INSTANCE_LAYERS=VK_LAYER_LODOS_fg \
  timeout 3m build/lodos-fg/present_headless 2>&1 | tee /tmp/T078.$1.log; }
run blit; run fsr
grep -q 'LODOS_FG fsr1 present ok' /tmp/T078.fsr.log
! grep -qiE 'llvmpipe|swiftshader|lavapipe' /tmp/T078.fsr.log
python3 -I - /tmp/T078-blit.png /tmp/T078-fsr.png <<'PY'
import sys,struct,zlib
def load(p):
  d=open(p,'rb').read(); assert d[:8]==b'\x89PNG\r\n\x1a\n'
  w,h=struct.unpack('>II',d[16:24]); ct=d[25]; bpp={2:3,6:4}[ct]
  i=8;idat=b''
  while i<len(d):
    n=struct.unpack('>I',d[i:i+4])[0]
    if d[i+4:i+8]==b'IDAT': idat+=d[i+8:i+8+n]
    i+=12+n
  raw=zlib.decompress(idat); st=w*bpp; rows=[]; prev=bytearray(st)
  for y in range(h):
    f=raw[y*(st+1)]; r=bytearray(raw[y*(st+1)+1:(y+1)*(st+1)])
    for x in range(st):
      a=r[x-bpp] if x>=bpp else 0; b=prev[x]; c=prev[x-bpp] if x>=bpp else 0
      if f==1: r[x]=(r[x]+a)&255
      elif f==2: r[x]=(r[x]+b)&255
      elif f==3: r[x]=(r[x]+(a+b)//2)&255
      elif f==4:
        p=a+b-c; pa,pb,pc=abs(p-a),abs(p-b),abs(p-c)
        r[x]=(r[x]+(a if pa<=pb and pa<=pc else b if pb<=pc else c))&255
    rows.append(r); prev=r
  return w,h,bpp,rows
def energy(w,h,bpp,rows):
  e=0;n=0
  for y in range(0,h-1,3):
    for x in range(0,w-1,3):
      g=rows[y][x*bpp+1]; e+=abs(g-rows[y][(x+1)*bpp+1])+abs(g-rows[y+1][x*bpp+1]); n+=1
  return e/n
A=load(sys.argv[1]); B=load(sys.argv[2])
assert A[:2]==(1280,720) and B[:2]==(1280,720),(A[:2],B[:2])
assert A[3]!=B[3],'fsr dump identical to blit'
ea,eb=energy(*A),energy(*B); print('energy blit=%.3f fsr=%.3f'%(ea,eb)); assert eb>ea,'fsr not sharper'
PY
cp /tmp/T078-fsr.png docs/screens/T078-fsr.png
echo PASS
