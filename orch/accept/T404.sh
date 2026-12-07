#!/bin/bash
set -e; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
f=docs/research/gnome49-proot.md
grep -q '^## T404 full session' $f || { echo "no T404 section"; exit 1; }
S=$(sed -n '/^## T404 full session/,$p' $f)
for k in SESSION_STARTED LOGIN_USER_OK SCREENSHOT; do grep -qE "^$k=(yes|no|real|none)" <<<"$S" || { echo "missing $k"; exit 1; }; done
grep -qE '^SYSTEMD1_CALLS=[0-9]+' <<<"$S" || { echo SYSTEMD1_CALLS; exit 1; }
grep -qE '^SHIM_FAILS=.{3,}' <<<"$S" || { echo SHIM_FAILS; exit 1; }
grep -qE '^NEXT2=.{10,}' <<<"$S" || { echo NEXT2; exit 1; }
c=docs/research/gnome51-systemd1-calls.txt; [ -s $c ] || { echo "no calls log"; exit 1; }
n=$(grep -cE 'member=|method call' $c || true); grep -qE "^SYSTEMD1_CALLS=$n( |$)" <<<"$S" || echo "warn: SYSTEMD1_CALLS != log count $n"
grep -q '^SESSION_STARTED=yes' <<<"$S" || { echo "session not started"; exit 1; }
grep -q '^SCREENSHOT=real' <<<"$S" || { echo "need real screenshot"; exit 1; }
p=docs/screens/T404-gnome.png; file $p | grep -q PNG || { echo "no PNG"; exit 1; }
python3 - $p <<'PY' || { echo "PNG too small or flat (not real compositor pixels)"; exit 1; }
import sys,zlib,struct
d=open(sys.argv[1],'rb').read(); w,h=struct.unpack('>II',d[16:24])
assert w>=640 and h>=480, (w,h)
idat=b''.join(d[i+8:i+8+struct.unpack('>I',d[i:i+4])[0]] for i in range(8,len(d)) if d[i+4:i+8]==b'IDAT')
raw=zlib.decompress(idat); assert len(set(raw[::97]))>40, "flat image"
PY
echo PASS
