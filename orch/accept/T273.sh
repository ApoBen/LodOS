#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
[ -x scripts/pc-phoc-ahb.sh ] || { echo "missing scripts/pc-phoc-ahb.sh"; exit 1; }
ls patches/wlroots/ | grep -qi ahb || { echo "no ahb wlroots patch"; exit 1; }
grep -qi 'ZERO_COPY_PRESENT' patches/wlroots/README.md || { echo "README lacks section"; exit 1; }
W=$(mktemp -d); trap 'rm -rf $W' EXIT
timeout 120 scripts/pc-phoc-ahb.sh on $W/on >$W/on.out 2>&1 || { tail -20 $W/on.out; exit 1; }
timeout 120 scripts/pc-phoc-ahb.sh off $W/off >$W/off.out 2>&1 || { tail -20 $W/off.out; exit 1; }
for m in on off; do [ -s $W/$m/phoc.log ] && [ -s $W/$m/frame.ppm ] || { echo "$m: missing phoc.log/frame.ppm"; exit 1; }; done
grep -qiE 'llvmpipe|softpipe|swiftshader' $W/on/phoc.log && { echo "software renderer"; exit 1; }
n=$(grep -cE '^.*ZERO_COPY_PRESENT slot=[0-9]+' $W/on/phoc.log || true)
[ "$n" -ge 3 ] || { echo "on: ZERO_COPY_PRESENT count $n < 3"; tail -20 $W/on/phoc.log; exit 1; }
grep -q 'LODOS_WLR_AHB fallback' $W/on/phoc.log && { echo "on: fell back"; exit 1; }
grep -q 'ZERO_COPY_PRESENT' $W/off/phoc.log && { echo "off: still zero-copy"; exit 1; }
python3 - $W/on/frame.ppm $W/off/frame.ppm <<'PY'
import sys
def px(p):
    d=open(p,'rb').read(); parts=d.split(maxsplit=4); return parts[4]
a,b=px(sys.argv[1]),px(sys.argv[2])
nz=sum(1 for i in range(0,len(a),97) if a[i]); 
assert nz>len(a)//97//20, "on frame mostly black"
diff=sum(1 for i in range(0,min(len(a),len(b)),97) if abs(a[i]-b[i])>8)
assert diff < len(a)//97//10, f"on/off frames differ ({diff})"
print("frames ok")
PY
echo PASS
