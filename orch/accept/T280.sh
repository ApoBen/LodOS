#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
# resource: script runs ./gradlew (claims gradle lane)
cd "$(git rev-parse --show-toplevel)"
source orch/local/env 2>/dev/null || true
[ -n "${TABLET_SERIAL:-}" ] || { echo "no TABLET_SERIAL"; exit 1; }
S=scripts/tablet-app-showcase.sh; [ -x $S ] || { echo "missing $S"; exit 1; }
L=$(bash $S 2>&1 | tail -200) || { echo "$L" | tail -30; echo "script rc!=0"; exit 1; }
echo "$L" | tail -20
grep -qE '^APP_GL_RENDERER=.*(Turnip|Adreno)' <<<"$L" || { echo "renderer not Turnip/Adreno"; exit 1; }
grep -qiE '^APP_GL_RENDERER=.*(llvmpipe|softpipe)' <<<"$L" && { echo "software renderer"; exit 1; }
P=docs/screens/T280-tablet-app.png; [ -s $P ] || { echo "no PNG"; exit 1; }
python3 -I - "$P" <<'PY'
import sys,zlib,struct
d=open(sys.argv[1],'rb').read(); assert d[:8]==b'\x89PNG\r\n\x1a\n'
i=8;w=h=0;idat=b''
while i<len(d):
    n,t=struct.unpack('>I4s',d[i:i+8]); c=d[i+8:i+8+n]; i+=12+n
    if t==b'IHDR': w,h=struct.unpack('>II',c[:8])
    if t==b'IDAT': idat+=c
raw=zlib.decompress(idat); vals=raw[::97]
m=sum(vals)/len(vals); sd=(sum((v-m)**2 for v in vals)/len(vals))**.5
print(f"PNG {w}x{h} mean={m:.1f} sd={sd:.1f}"); sys.exit(0 if sd>5 else 1)
PY
fg=$(adb -s "$TABLET_SERIAL" shell dumpsys activity activities 2>/dev/null | grep -m1 -E 'mResumedActivity|topResumedActivity' || true)
grep -q 'org.lodos.app' <<<"$fg" || { echo "LodOS app not in foreground: $fg"; exit 1; }
echo PASS
